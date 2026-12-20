import 'dart:async';
import 'dart:math' as math;

import 'package:cli_update/cli_update.dart';
import 'package:interactive_console/interactive_console.dart';

import '../config/resolved_run_config.dart';
import '../config/run_builder_config.dart';
import '../config/template_processor.dart';
import '../engine/file_watcher.dart';
import '../engine/package_run_manager.dart';
import '../engine/run_history.dart';
import '../runners/runner.dart';
import '../web/web_server.dart';
import '../workspace/workspace_scanner.dart';

/// Resolves a [ThemePreference] to an [interactive_console] theme.
ConsoleThemeData resolveConsoleTheme(ThemePreference preference) {
  return switch (preference) {
    ThemePreference.light => ConsoleThemeData.light,
    ThemePreference.dark => ConsoleThemeData.dark,
    ThemePreference.auto => ConsoleThemeData.auto(),
  };
}

/// Top-level `run_builder` application widget that starts the
/// [PackageRunManager] and [RunBuilderWebServer] and renders the dashboard.
class const RunBuilderApp({
  final bool autorun = true,
  final String configPath = '.run_builder.yaml',
  final int historyLimit = 5,
  super.key,
  final int maxWidth = -1,
  required final List<WorkspacePackage> packages,
  final int port = 0,
  required final Map<String, List<Runner>> runnersByPackagePath,
  required final ConsoleThemeData theme,
  final Future<UpdateCheckResult?>? updateCheck,
  final DirectoryWatcher? watchConfigDirectory,
  required final String workspaceRoot,
}) extends StatefulWidget {
  @override
  State<RunBuilderApp> createState() => _RunBuilderAppState();
}

class _RunBuilderAppState() extends State<RunBuilderApp> {
  var _configChanged = false;
  ConfigFileWatcher? _configWatcher;
  PackageRunManager? _manager;
  int? _maxWidth;
  String? _reloadError;
  var _reloading = false;
  var _starting = false;
  var _updateAvailable = false;
  RunBuilderWebServer? _webServer;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
    final updateCheck = widget.updateCheck;
    if (updateCheck != null) {
      unawaited(
        updateCheck.then((result) {
          if (mounted && (result?.updateAvailable ?? false)) {
            setState(() {
              _updateAvailable = true;
            });
          }
        }, onError: (Object _, StackTrace _) {}),
      );
    }
  }

  @override
  void dispose() {
    final configWatcher = _configWatcher;
    final manager = _manager;
    final webServer = _webServer;
    _configWatcher = null;
    _manager = null;
    _webServer = null;
    configWatcher?.dispose();
    if (manager != null) {
      unawaited(manager.forceQuit().whenComplete(manager.dispose));
    }
    if (webServer != null) {
      unawaited(webServer.close());
    }
    super.dispose();
  }

  Future<void> _reloadConfig() async {
    final manager = _manager;
    if (manager == null || _reloading || !mounted) return;
    _reloading = true;
    try {
      final resolved = loadResolvedConfig(configPath: widget.configPath);
      if (resolved.validationErrors.isNotEmpty) {
        if (mounted) {
          setState(() {
            _reloadError = resolved.validationErrors.join('; ');
          });
        }
        return;
      }
      if (mounted) {
        setState(() {
          _configChanged = false;
          _reloadError = null;
          _maxWidth = resolved.loaded.config.maxWidth;
        });
      }
      await manager.reload(
        autorun: resolved.loaded.config.autorun,
        historyLimit: resolved.loaded.config.history,
        packages: resolved.workspace.packages,
        runnersByPackagePath: resolved.runnersByPackagePath,
        workspaceRoot: resolved.workspace.rootPath,
      );
    } on ConfigException catch (e) {
      if (mounted) {
        setState(() => _reloadError = e.message);
      }
    } on WorkspaceException catch (e) {
      if (mounted) {
        setState(() => _reloadError = e.message);
      }
    } finally {
      _reloading = false;
    }
  }

  Future<void> _start() async {
    if (_starting || !mounted) return;
    _starting = true;
    final manager = PackageRunManager(
      autorun: widget.autorun,
      historyLimit: widget.historyLimit,
      packages: widget.packages,
      runnersByPackagePath: widget.runnersByPackagePath,
      workspaceRoot: widget.workspaceRoot,
    );
    final webServer = RunBuilderWebServer(
      isDark: widget.theme.name == 'dark',
      manager: manager,
      workspaceRoot: widget.workspaceRoot,
    );
    await webServer.start(preferredPort: widget.port);
    if (!mounted) {
      await webServer.close();
      manager.dispose();
      return;
    }
    final configWatcher = ConfigFileWatcher(
      configPath: widget.configPath,
      onChanged: () {
        if (mounted && !_configChanged) {
          setState(() => _configChanged = true);
        }
      },
      watchDirectory: widget.watchConfigDirectory,
    )..start();
    setState(() {
      _configWatcher = configWatcher;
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
          configChanged: _configChanged,
          configPath: widget.configPath,
          manager: manager,
          maxWidth: _maxWidth ?? widget.maxWidth,
          onReloadConfig: () => unawaited(_reloadConfig()),
          reloadError: _reloadError,
          serverUrl: webServer.url,
          updateAvailable: _updateAvailable,
          workspaceRoot: widget.workspaceRoot,
        ),
      );
    }

    return const Screen(
      canPop: false,
      child: Center(child: Spinner(label: 'Starting run_builder...')),
    );
  }
}

/// Live runner status dashboard backed by `interactive_console`.
class const RunnerDashboardScreen({
  final bool configChanged = false,
  final String configPath = '.run_builder.yaml',
  super.key,
  required final PackageRunManager manager,
  final int maxWidth = -1,
  final VoidCallback? onForceQuit,
  final VoidCallback? onReloadConfig,
  final VoidCallback? onSoftQuit,
  final String? reloadError,
  required final String serverUrl,
  final bool updateAvailable = false,
  required final String workspaceRoot,
}) extends StatefulWidget {
  @override
  State<RunnerDashboardScreen> createState() => _RunnerDashboardScreenState();
}

class _RunnerDashboardScreenState() extends State<RunnerDashboardScreen> {
  final _expandedPackages = <String>{};
  final _scrollController = ScrollController();

  var _focused = false;
  String? _selectedPackagePath;
  String? _selectedRunnerId;
  StreamSubscription<void>? _stateSub;

  @override
  void initState() {
    super.initState();
    _stateSub = widget.manager.onStateChanged.listen((_) {
      if (mounted) {
        setState(() {
          if (widget.manager.isAnyRunning) {
            _expandedPackages.clear();
            _selectedPackagePath = null;
            _selectedRunnerId = null;
          }
        });
      }
    });
  }

  @override
  void dispose() {
    unawaited(_stateSub?.cancel());
    _scrollController.dispose();
    super.dispose();
  }

  Widget _applySelectionHighlight({
    required Widget child,
    required bool selected,
    required ConsoleThemeData theme,
  }) {
    if (!selected || !_focused) return child;
    final bg = theme.selection.background ?? theme.focus.background;
    return DefaultTextStyle(
      style: theme.selection,
      child: bg != null ? ColoredBox(color: bg, child: child) : child,
    );
  }

  RunnerRun? _findStepRun(PackageRun? run, String runnerId) {
    if (run == null) return null;
    for (final step in run.steps) {
      if (step.runnerId == runnerId) return step;
    }
    return null;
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

  KeyResult _handleKey(KeyEvent event, List<PackageSnapshot> snapshots) {
    if (event.ctrl || event.alt || event.shift) {
      return KeyResult.ignored;
    }
    final page = math.max(1, _scrollController.viewportHeight - 1);
    if (widget.manager.isAnyRunning ||
        snapshots.any((s) => s.status == PackageStatus.running)) {
      if (!_scrollController.canScroll) {
        return KeyResult.ignored;
      }
      switch (event.key) {
        case LogicalKey.arrowUp:
          _scrollController.scrollBy(-1);
          return KeyResult.handled;
        case LogicalKey.arrowDown:
          _scrollController.scrollBy(1);
          return KeyResult.handled;
        case LogicalKey.pageUp:
          _scrollController.scrollBy(-page);
          return KeyResult.handled;
        case LogicalKey.pageDown:
          _scrollController.scrollBy(page);
          return KeyResult.handled;
        case LogicalKey.home:
          _scrollController.jumpTo(0);
          return KeyResult.handled;
        case LogicalKey.end:
          _scrollController.jumpTo(_scrollController.maxOffset);
          return KeyResult.handled;
        default:
          return KeyResult.ignored;
      }
    }
    final items = _navItems(snapshots);
    if (items.isEmpty) {
      return KeyResult.ignored;
    }
    final currentIndex = _resolveCursorIndex(items);

    if (currentIndex < 0) {
      switch (event.key) {
        case LogicalKey.arrowDown:
        case LogicalKey.home:
        case LogicalKey.pageDown:
          _selectNavItem(items.first, snapshots);
          return KeyResult.handled;
        case LogicalKey.arrowUp:
        case LogicalKey.end:
        case LogicalKey.pageUp:
          _selectNavItem(items.last, snapshots);
          return KeyResult.handled;
        default:
          return KeyResult.ignored;
      }
    }

    final currentItem = items[currentIndex];

    switch (event.key) {
      case LogicalKey.arrowUp:
        if (currentIndex > 0) {
          _selectNavItem(items[currentIndex - 1], snapshots);
        } else {
          setState(() {
            _selectedPackagePath = null;
            _selectedRunnerId = null;
          });
        }
        return KeyResult.handled;
      case LogicalKey.arrowDown:
        if (currentIndex < items.length - 1) {
          _selectNavItem(items[currentIndex + 1], snapshots);
        }
        return KeyResult.handled;
      case LogicalKey.pageUp:
        _selectNavItem(items[math.max(0, currentIndex - page)], snapshots);
        return KeyResult.handled;
      case LogicalKey.pageDown:
        _selectNavItem(
          items[math.min(items.length - 1, currentIndex + page)],
          snapshots,
        );
        return KeyResult.handled;
      case LogicalKey.home:
        _selectNavItem(items.first, snapshots);
        return KeyResult.handled;
      case LogicalKey.end:
        _selectNavItem(items.last, snapshots);
        return KeyResult.handled;
      case LogicalKey.space:
        if (currentItem.runnerId == null) {
          setState(() {
            _selectedPackagePath = currentItem.packagePath;
            _selectedRunnerId = null;
            if (!_expandedPackages.remove(currentItem.packagePath)) {
              _expandedPackages.add(currentItem.packagePath);
            }
          });
        } else {
          setState(() {
            _selectedPackagePath = currentItem.packagePath;
            _selectedRunnerId = currentItem.runnerId;
          });
          widget.manager.toggleStepEnabled(
            currentItem.packagePath,
            currentItem.runnerId!,
          );
        }
        return KeyResult.handled;
      case LogicalKey.enter:
        setState(() {
          _expandedPackages.remove(currentItem.packagePath);
          _selectedPackagePath = null;
          _selectedRunnerId = null;
        });
        unawaited(widget.manager.rerunPackageByPath(currentItem.packagePath));
        return KeyResult.handled;
      default:
        return KeyResult.ignored;
    }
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

  List<({String packagePath, String? runnerId})> _navItems(
    List<PackageSnapshot> snapshots,
  ) {
    final items = <({String packagePath, String? runnerId})>[];
    for (var i = 0; i < snapshots.length; i++) {
      final pkgKey = widget.manager.keyForSnapshot(i);
      items.add((packagePath: pkgKey, runnerId: null));
      if (_expandedPackages.contains(pkgKey)) {
        for (final stepId in widget.manager.stepsForPackage(pkgKey)) {
          items.add((packagePath: pkgKey, runnerId: stepId));
        }
      }
    }
    return items;
  }

  int _resolveCursorIndex(
    List<({String packagePath, String? runnerId})> items,
  ) {
    if (items.isEmpty || _selectedPackagePath == null) return -1;
    final exact = items.indexWhere(
      (i) =>
          i.packagePath == _selectedPackagePath &&
          i.runnerId == _selectedRunnerId,
    );
    if (exact >= 0) return exact;
    return items.indexWhere(
      (i) => i.packagePath == _selectedPackagePath && i.runnerId == null,
    );
  }

  int _rowIndexForTarget(
    List<PackageSnapshot> snapshots,
    ({String packagePath, String? runnerId}) target, {
    required bool isMultiPackage,
  }) {
    var row = 0;
    for (var i = 0; i < snapshots.length; i++) {
      final pkg = snapshots[i];
      final pkgKey = widget.manager.keyForSnapshot(i);
      if (target.packagePath == pkgKey && target.runnerId == null) {
        return row;
      }
      row++;
      final latestRun = pkg.runs.isNotEmpty ? pkg.runs.first : null;
      if (_expandedPackages.contains(pkgKey)) {
        for (final stepId in widget.manager.stepsForPackage(pkgKey)) {
          if (target.packagePath == pkgKey && target.runnerId == stepId) {
            return row;
          }
          row++;
          final stepRun = _findStepRun(latestRun, stepId);
          if (stepRun != null &&
              (stepRun.status == StepStatus.error ||
                  stepRun.status == StepStatus.fatal)) {
            row += _tailLines(stepRun.lines).length;
          }
        }
      } else if (!isMultiPackage) {
        if (latestRun != null) {
          if (pkg.status == PackageStatus.running &&
              pkg.currentRunnerId != null) {
            row++;
          } else if ((pkg.status == PackageStatus.error ||
                  pkg.status == PackageStatus.fatal) &&
              latestRun.failedStep != null) {
            final failed = latestRun.steps.firstWhere(
              (s) => s.runnerId == latestRun.failedStep,
              orElse: () => latestRun.steps.first,
            );
            row += 1 + _tailLines(failed.lines).length;
          }
        }
      }
    }
    return 0;
  }

  void _selectNavItem(
    ({String packagePath, String? runnerId}) target,
    List<PackageSnapshot> snapshots,
  ) {
    final rowIdx = _rowIndexForTarget(
      snapshots,
      target,
      isMultiPackage: snapshots.length > 1,
    );
    setState(() {
      _selectedPackagePath = target.packagePath;
      _selectedRunnerId = target.runnerId;
    });
    _scrollController.ensureVisible(itemHeight: 1, itemTop: rowIdx);
  }

  List<LogLine> _tailLines(List<LogLine> lines, {int count = 10}) {
    if (lines.length <= count) return lines;
    return lines.sublist(lines.length - count);
  }

  List<Widget> _buildPackageRows(
    PackageSnapshot pkg,
    ConsoleThemeData theme, {
    required ({String packagePath, String? runnerId})? activeItem,
    required bool isMultiPackage,
    required String pkgKey,
  }) {
    final level = switch (pkg.status) {
      PackageStatus.idle => StatusLevel.info,
      PackageStatus.running => StatusLevel.warning,
      PackageStatus.success => StatusLevel.success,
      PackageStatus.error => StatusLevel.error,
      PackageStatus.fatal => StatusLevel.error,
    };

    final latestRun = pkg.runs.isNotEmpty ? pkg.runs.first : null;
    final currentStepIndex = latestRun != null && pkg.currentRunnerId != null
        ? latestRun.steps.indexWhere((s) => s.runnerId == pkg.currentRunnerId)
        : -1;
    final counts = widget.manager.stepCountsForPackage(pkgKey);
    final hasDisabled = counts.enabled < counts.total;
    final isHeaderSelected =
        activeItem != null &&
        activeItem.packagePath == pkgKey &&
        activeItem.runnerId == null;

    final left = hasDisabled
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(pkg.name, style: theme.text.copyWith(bold: isMultiPackage)),
              const SizedBox(width: 1),
              Text('[${counts.enabled}/${counts.total}]', style: theme.muted),
            ],
          )
        : Text(pkg.name, style: theme.text.copyWith(bold: isMultiPackage));

    final headerRow = _applySelectionHighlight(
      child: LeaderRow(
        left: left,
        right: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pkg.status == PackageStatus.running &&
                pkg.currentRunnerId != null) ...[
              if (pkg.inRecovery) ...[
                StatusText('[recovery]', level: StatusLevel.warning),
                const SizedBox(width: 1),
              ],
              Text('[${pkg.currentRunnerId}]', style: theme.muted),
              const SizedBox(width: 1),
              if (isMultiPackage && currentStepIndex >= 0) ...[
                Text(
                  '[${currentStepIndex + 1}/${latestRun!.steps.length}]',
                  style: theme.muted,
                ),
                const SizedBox(width: 1),
              ],
            ],
            if (pkg.status == PackageStatus.running &&
                pkg.elapsedMs != null) ...[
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
      ),
      selected: isHeaderSelected,
      theme: theme,
    );

    if (_expandedPackages.contains(pkgKey)) {
      final rows = <Widget>[headerRow];
      for (final stepId in widget.manager.stepsForPackage(pkgKey)) {
        final stepRun = _findStepRun(latestRun, stepId);
        final isDisabled = widget.manager.isStepDisabled(pkgKey, stepId);
        final isStepSelected =
            activeItem != null &&
            activeItem.packagePath == pkgKey &&
            activeItem.runnerId == stepId;
        rows.add(
          _applySelectionHighlight(
            child: _buildCheckboxStepRow(
              isDisabled: isDisabled,
              isSelected: isStepSelected && _focused,
              runnerId: stepId,
              stepRun: stepRun,
              theme: theme,
            ),
            selected: isStepSelected,
            theme: theme,
          ),
        );
        if (stepRun != null &&
            (stepRun.status == StepStatus.error ||
                stepRun.status == StepStatus.fatal)) {
          for (final line in _tailLines(stepRun.lines)) {
            rows.add(
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(line.text, style: theme.muted),
              ),
            );
          }
        }
      }
      return rows;
    }

    if (!isMultiPackage) {
      if (latestRun == null) return [headerRow];
      final children = <Widget>[headerRow];
      if (pkg.status == PackageStatus.running && pkg.currentRunnerId != null) {
        final idx = latestRun.steps.indexWhere(
          (s) => s.runnerId == pkg.currentRunnerId,
        );
        children.add(
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Text(
              'step ${idx + 1}/${latestRun.steps.length}: ${pkg.currentRunnerId}',
              style: theme.muted,
            ),
          ),
        );
      } else if ((pkg.status == PackageStatus.error ||
              pkg.status == PackageStatus.fatal) &&
          latestRun.failedStep != null) {
        final failed = latestRun.steps.firstWhere(
          (s) => s.runnerId == latestRun.failedStep,
          orElse: () => latestRun.steps.first,
        );
        final prefix = pkg.status == PackageStatus.fatal ? 'fatal' : 'failed';
        children.add(
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: StatusText(
              '$prefix: ${failed.runnerId} (${failed.summary})',
              level: StatusLevel.error,
            ),
          ),
        );
        for (final line in _tailLines(failed.lines)) {
          children.add(
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(line.text, style: theme.muted),
            ),
          );
        }
      }
      return children;
    }

    return [headerRow];
  }

  Widget _buildCheckboxStepRow({
    required bool isDisabled,
    required bool isSelected,
    required String runnerId,
    required RunnerRun? stepRun,
    required ConsoleThemeData theme,
  }) {
    final indicator = isDisabled ? '[ ]' : '[x]';
    final indicatorStyle = isSelected
        ? theme.selection
        : (isDisabled ? theme.muted : theme.success);
    final glyphInfo = stepRun == null
        ? null
        : switch (stepRun.status) {
            StepStatus.success => ('✓', StatusLevel.success),
            StepStatus.running => ('▶', StatusLevel.warning),
            StepStatus.pending => ('·', StatusLevel.info),
            StepStatus.error => ('✗', StatusLevel.error),
            StepStatus.fatal => ('✗', StatusLevel.error),
            StepStatus.skipped => ('-', StatusLevel.info),
          };

    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Row(
        children: [
          Text(indicator, style: indicatorStyle),
          const SizedBox(width: 1),
          if (glyphInfo != null) ...[
            StatusText(glyphInfo.$1, level: glyphInfo.$2),
            const SizedBox(width: 1),
          ],
          Text(
            runnerId,
            style: isSelected
                ? theme.selection
                : (isDisabled ? theme.muted : theme.text),
          ),
          if (stepRun != null && stepRun.summary.isNotEmpty) ...[
            const SizedBox(width: 2),
            Text(stepRun.summary, style: theme.muted),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final snapshots = widget.manager.snapshots;
    final lastChange = widget.manager.lastStatusChange;
    final paused = widget.manager.isPaused;
    final softQuitting = widget.manager.isSoftQuitting;
    final isMultiPackage = snapshots.length > 1;

    final navItems = _navItems(snapshots);
    final activeIdx = _resolveCursorIndex(navItems);
    final activeItem = activeIdx >= 0 ? navItems[activeIdx] : null;

    final rows = <Widget>[
      for (var i = 0; i < snapshots.length; i++)
        ..._buildPackageRows(
          snapshots[i],
          theme,
          activeItem: activeItem,
          isMultiPackage: isMultiPackage,
          pkgKey: widget.manager.keyForSnapshot(i),
        ),
    ];

    final packageList = Focusable(
      autofocus: true,
      keyBindings: const [
        KeyBinding(
          description: 'Move up',
          hotkey: Hotkey(key: LogicalKey.arrowUp),
        ),
        KeyBinding(
          description: 'Move down',
          hotkey: Hotkey(key: LogicalKey.arrowDown),
        ),
        KeyBinding(
          description: 'Open package / toggle step',
          hotkey: Hotkey.space,
        ),
        KeyBinding(description: 'Rerun package', hotkey: Hotkey.enter),
      ],
      onFocusChange: (focused) {
        if (mounted && _focused != focused) {
          setState(() => _focused = focused);
        }
      },
      onKey: (event) => _handleKey(event, snapshots),
      child: ScrollView(
        controller: _scrollController,
        enabled: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: rows,
        ),
      ),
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

    final hotkeys = <Hotkey, VoidCallback>{
      if (!widget.manager.isBuiltinOverridden('r'))
        Hotkey.char('r', label: 'Refresh'): () =>
            unawaited(widget.manager.refreshAll()),
      if (widget.configChanged && !widget.manager.isBuiltinOverridden('R'))
        Hotkey.char('R', label: 'Reload Config'): () =>
            widget.onReloadConfig?.call(),
      if (!paused && !widget.manager.isBuiltinOverridden('p'))
        Hotkey.char('p', label: 'Pause'): widget.manager.pause,
      if (paused && !widget.manager.isBuiltinOverridden('u'))
        Hotkey.char('u', label: 'Unpause'): () =>
            unawaited(widget.manager.unpause()),
      for (final key in widget.manager.hotkeyBindings.keys)
        Hotkey.char(key, label: widget.manager.describeHotkey(key)): () =>
            unawaited(widget.manager.triggerHotkey(key)),
      if (!widget.manager.isBuiltinOverridden('q'))
        Hotkey.char('q', label: 'Soft Quit'): _handleSoftQuit,
      if (!widget.manager.isBuiltinOverridden('Q'))
        Hotkey.char('Q', label: 'Force Quit'): _handleForceQuit,
    };

    return Screen(
      canPop: false,
      hotkeys: hotkeys,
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
                    const SizedBox(width: 2),
                    Text('Config: ${widget.configPath}', style: theme.muted),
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
                if (!widget.manager.autorun) ...[
                  const SizedBox(width: 1),
                  Text('[autorun: off]', style: theme.muted),
                ],
                if (paused && !softQuitting) ...[
                  const SizedBox(width: 1),
                  const StatusText('[PAUSED]', level: StatusLevel.warning),
                ],
                if (softQuitting) ...[
                  const SizedBox(width: 1),
                  const StatusText(
                    '[SOFT QUITTING - waiting for idle]',
                    level: StatusLevel.warning,
                  ),
                ],
                if (widget.updateAvailable) ...[
                  const Spacer(),
                  const StatusText(
                    '<Update Available>',
                    level: StatusLevel.warning,
                  ),
                ],
              ],
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1),
          child: widget.reloadError == null
              ? constrainedBody
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StatusText(
                      'Config reload error: ${widget.reloadError}',
                      level: StatusLevel.error,
                    ),
                    Expanded(child: constrainedBody),
                  ],
                ),
        ),
      ),
    );
  }
}
