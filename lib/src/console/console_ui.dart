import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../runner/build_runner_state.dart';
import '../workspace/workspace_scanner.dart';
import 'console_theme.dart';

enum ConsoleKey {
  up,
  down,
  enter,
  space,
  charA,
  charR,
  charC,
  charQ,
  charShiftQ,
  ctrlC,
  other,
}

class ConsoleController({
  final int maxWidth = 120,
  required final ConsoleTheme theme,
}) {
  final _keyController = StreamController<ConsoleKey>.broadcast();
  var _active = false;
  StreamSubscription<List<int>>? _stdinSub;

  static String formatDotGap(int gap) {
    if (gap <= 0) return '';
    if (gap < 3) return ' ' * gap;
    return ' ${'.' * (gap - 2)} ';
  }

  static int resolveColumns({
    required int maxWidth,
    required int terminalColumns,
  }) {
    if (maxWidth < 0) return terminalColumns;
    return terminalColumns < maxWidth ? terminalColumns : maxWidth;
  }

  static String _formatRoundedTenths(int elapsedMs) {
    final roundedTenths = ((elapsedMs + 50) ~/ 100);
    final seconds = roundedTenths / 10.0;
    return '${seconds.toStringAsFixed(1)}s';
  }

  static String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  static String _padBar(String coloredText, int cols, {required String bg}) {
    // Strips ANSI codes to calculate visible length for right padding.
    final visible = coloredText.replaceAll(RegExp(r'\x1b\[[0-9;]*m'), '');
    final pad = (cols - visible.length).clamp(0, cols);
    return '$coloredText$bg${' ' * pad}\x1b[0m';
  }

  static String _truncate(String s, int maxLen) {
    if (s.length <= maxLen) return s;
    if (maxLen <= 1) return s.substring(0, maxLen);
    return '${s.substring(0, maxLen - 1)}…';
  }

  int get columns =>
      resolveColumns(maxWidth: maxWidth, terminalColumns: terminalColumns);

  Stream<ConsoleKey> get keys => _keyController.stream;

  int get rows => stdout.hasTerminal ? stdout.terminalLines : 24;

  int get terminalColumns => stdout.hasTerminal ? stdout.terminalColumns : 80;

  void dispose() {
    exit();
    _keyController.close();
  }

  void enter() {
    if (_active) return;
    _active = true;
    if (stdin.hasTerminal) {
      stdin.echoMode = false;
      stdin.lineMode = false;
    }
    if (stdout.hasTerminal) {
      stdout.write('\x1b[?1049h\x1b[?25l\x1b[2J\x1b[H');
    }
    _stdinSub = stdin.listen(_handleRawBytes);
  }

  void exit() {
    if (!_active) return;
    _active = false;
    _stdinSub?.cancel();
    _stdinSub = null;
    if (stdin.hasTerminal) {
      try {
        stdin.lineMode = true;
        stdin.echoMode = true;
      } on StdinException {
        // Ignore if stdin is already closed.
      }
    }
    if (stdout.hasTerminal) {
      stdout.write('\x1b[?25h\x1b[?1049l${theme.reset}');
    }
  }

  String formatRunnerScreen({
    required DateTime? lastStatusChange,
    required List<PackageRunnerSnapshot> packages,
    required String serverUrl,
    required bool softQuitting,
    int? terminalColumnsOverride,
    int? totalRowsOverride,
    required String workspaceRoot,
  }) {
    final fullCols = terminalColumnsOverride ?? terminalColumns;
    final packageCols = resolveColumns(
      maxWidth: maxWidth,
      terminalColumns: fullCols,
    );
    final totalRows = totalRowsOverride ?? rows;
    final buf = StringBuffer('\x1b[H');

    // Header
    final quitNote = softQuitting
        ? ' ${theme.statusRunning}[SOFT QUITTING - waiting for idle]${theme.reset}${theme.headerBg}'
        : '';
    buf.write(
      _padBar(
        '${theme.headerBg}${theme.headerFg}${theme.bold} run_builder ${theme.reset}${theme.headerBg}${theme.muted}($workspaceRoot)$quitNote${theme.reset}',
        fullCols,
        bg: theme.headerBg,
      ),
    );
    buf.write('\x1b[K\n');

    // Hotkey bar in header
    buf.write(
      '${theme.accent} Hotkeys: [r] Refresh  [c] Clean & Restart  [q] Soft Quit  [Q] Force Quit${theme.reset}\x1b[K\n',
    );
    buf.write('${theme.border}${'─' * fullCols}${theme.reset}\x1b[K\n');

    // Package list
    final bodyRows = (totalRows - 5).clamp(1, 1000);
    for (var i = 0; i < bodyRows; i++) {
      if (i >= packages.length) {
        buf.write('\x1b[K\n');
        continue;
      }
      final pkg = packages[i];
      final statusLabel = pkg.status.label;
      final statusColor = switch (pkg.status) {
        RunnerStatus.running => theme.statusRunning,
        RunnerStatus.complete => theme.statusComplete,
        RunnerStatus.error => theme.statusError,
      };

      final timerText =
          pkg.status == RunnerStatus.running && pkg.elapsedMs != null
          ? '${_formatRoundedTenths(pkg.elapsedMs!)} '
          : '';

      final rightPlain = '$timerText$statusLabel ';
      final leftMax = (packageCols - rightPlain.length - 2).clamp(
        10,
        packageCols,
      );
      final leftPlain = ' ${pkg.name}';
      final leftTruncated = _truncate(leftPlain, leftMax);
      final gap = (packageCols - leftTruncated.length - rightPlain.length)
          .clamp(1, packageCols);

      final gapDots = formatDotGap(gap);

      buf.write(
        '${theme.text}$leftTruncated${theme.reset}${theme.border}$gapDots${theme.reset}${theme.muted}$timerText${theme.reset}$statusColor${theme.bold}$statusLabel${theme.reset} \x1b[K\n',
      );
    }

    // Footer fixed at bottom
    buf.write('\x1b[J');
    buf.write('\x1b[${totalRows - 1};1H');
    buf.write('${theme.border}${'─' * fullCols}${theme.reset}\x1b[K\n');

    final leftFooter = ' Web UI: $serverUrl';
    final timeStr = lastStatusChange != null
        ? _formatTime(lastStatusChange)
        : '--:--:--';
    final rightFooter = 'Last change: $timeStr ';
    final footerGap = (fullCols - leftFooter.length - rightFooter.length).clamp(
      1,
      fullCols,
    );
    final footerLine = '$leftFooter${' ' * footerGap}$rightFooter';

    buf.write(
      '${theme.footerBg}${theme.footerFg}${_truncate(footerLine, fullCols).padRight(fullCols)}${theme.reset}',
    );

    return buf.toString();
  }

  Future<List<WorkspacePackage>?> promptPackageSelection(
    List<WorkspacePackage> packages,
    String workspaceRoot,
  ) async {
    final selected = List<bool>.generate(
      packages.length,
      (i) => packages[i].usesBuildRunner,
    );
    var cursor = 0;
    var scrollOffset = 0;

    void render() {
      final fullCols = terminalColumns;
      final packageCols = columns;
      final totalRows = rows;
      final listHeight = (totalRows - 7).clamp(3, packages.length);

      if (cursor < scrollOffset) {
        scrollOffset = cursor;
      } else if (cursor >= scrollOffset + listHeight) {
        scrollOffset = cursor - listHeight + 1;
      }

      final buf = StringBuffer('\x1b[H');
      buf.write(
        _padBar(
          '${theme.headerBg}${theme.headerFg}${theme.bold} run_builder - Select Packages ${theme.reset}',
          fullCols,
          bg: theme.headerBg,
        ),
      );
      buf.write('\x1b[K\n');
      buf.write(
        '${theme.muted} Workspace: $workspaceRoot${theme.reset}\x1b[K\n',
      );
      buf.write(
        '${theme.accent} [↑/↓] Move  [Space] Toggle  [a] Toggle All  [Enter] Start  [q] Quit${theme.reset}\x1b[K\n',
      );
      buf.write('${theme.border}${'─' * fullCols}${theme.reset}\x1b[K\n');

      for (var i = 0; i < listHeight; i++) {
        final idx = scrollOffset + i;
        if (idx >= packages.length) {
          buf.write('\x1b[K\n');
          continue;
        }
        final pkg = packages[idx];
        final isCursor = idx == cursor;
        final isSelected = selected[idx];
        final check = isSelected ? '[x]' : '[ ]';
        final brTag = pkg.usesBuildRunner ? ' (build_runner)' : '';
        final lineText = ' $check ${pkg.name}  ${pkg.relativePath}$brTag';

        if (isCursor) {
          buf.write(
            '${theme.selectionBg}${theme.selectionFg}${theme.bold}${_truncate(lineText, packageCols).padRight(packageCols)}${theme.reset}\x1b[K\n',
          );
        } else {
          final checkColor = isSelected ? theme.statusComplete : theme.muted;
          final nameColor = isSelected ? theme.text : theme.muted;
          final tagColor = theme.accent;
          buf.write(
            ' $checkColor$check${theme.reset} $nameColor${pkg.name}${theme.reset} ${theme.muted}${pkg.relativePath}${theme.reset}$tagColor$brTag${theme.reset}\x1b[K\n',
          );
        }
      }

      final selectedCount = selected.where((e) => e).length;
      buf.write('\x1b[J');
      buf.write('\x1b[${totalRows - 1};1H');
      buf.write('${theme.border}${'─' * fullCols}${theme.reset}\x1b[K\n');
      buf.write(
        _padBar(
          '${theme.footerBg}${theme.footerFg} Selected: $selectedCount / ${packages.length} packages  (theme: ${theme.name})${theme.reset}',
          fullCols,
          bg: theme.footerBg,
        ),
      );
      stdout.write(buf.toString());
    }

    render();

    await for (final key in keys) {
      switch (key) {
        case ConsoleKey.up:
          if (cursor > 0) {
            cursor--;
            render();
          }
        case ConsoleKey.down:
          if (cursor < packages.length - 1) {
            cursor++;
            render();
          }
        case ConsoleKey.space:
          selected[cursor] = !selected[cursor];
          render();
        case ConsoleKey.charA:
          final allSelected = selected.every((e) => e);
          for (var i = 0; i < selected.length; i++) {
            selected[i] = !allSelected;
          }
          render();
        case ConsoleKey.enter:
          final chosen = <WorkspacePackage>[];
          for (var i = 0; i < packages.length; i++) {
            if (selected[i]) chosen.add(packages[i]);
          }
          if (chosen.isNotEmpty) {
            return chosen;
          }
        case ConsoleKey.charQ:
        case ConsoleKey.charShiftQ:
        case ConsoleKey.ctrlC:
          return null;
        default:
          break;
      }
    }
    return null;
  }

  void renderRunnerScreen({
    required DateTime? lastStatusChange,
    required List<PackageRunnerSnapshot> packages,
    required String serverUrl,
    required bool softQuitting,
    required String workspaceRoot,
  }) {
    stdout.write(
      formatRunnerScreen(
        lastStatusChange: lastStatusChange,
        packages: packages,
        serverUrl: serverUrl,
        softQuitting: softQuitting,
        workspaceRoot: workspaceRoot,
      ),
    );
  }

  void _handleRawBytes(List<int> bytes) {
    if (bytes.isEmpty) return;

    // Escape sequences for arrow keys
    if (bytes.length >= 3 && bytes[0] == 27 && bytes[1] == 91) {
      switch (bytes[2]) {
        case 65:
          _keyController.add(ConsoleKey.up);
          return;
        case 66:
          _keyController.add(ConsoleKey.down);
          return;
      }
    }

    for (final byte in bytes) {
      if (byte == 3) {
        _keyController.add(ConsoleKey.ctrlC);
      } else if (byte == 10 || byte == 13) {
        _keyController.add(ConsoleKey.enter);
      } else if (byte == 32) {
        _keyController.add(ConsoleKey.space);
      } else {
        final ch = utf8.decode([byte], allowMalformed: true);
        switch (ch) {
          case 'k':
            _keyController.add(ConsoleKey.up);
          case 'j':
            _keyController.add(ConsoleKey.down);
          case 'a':
          case 'A':
            _keyController.add(ConsoleKey.charA);
          case 'r':
            _keyController.add(ConsoleKey.charR);
          case 'c':
            _keyController.add(ConsoleKey.charC);
          case 'q':
            _keyController.add(ConsoleKey.charQ);
          case 'Q':
            _keyController.add(ConsoleKey.charShiftQ);
          default:
            _keyController.add(ConsoleKey.other);
        }
      }
    }
  }
}
