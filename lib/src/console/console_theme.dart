import 'dart:io';

import '../cli/cli_args.dart';

class ConsoleTheme {
  const ConsoleTheme({
    required this.name,
    required this.reset,
    required this.bold,
    required this.dim,
    required this.headerBg,
    required this.headerFg,
    required this.accent,
    required this.text,
    required this.muted,
    required this.selectionBg,
    required this.selectionFg,
    required this.statusRunning,
    required this.statusComplete,
    required this.statusError,
    required this.footerBg,
    required this.footerFg,
    required this.border,
  });

  final String name;
  final String reset;
  final String bold;
  final String dim;
  final String headerBg;
  final String headerFg;
  final String accent;
  final String text;
  final String muted;
  final String selectionBg;
  final String selectionFg;
  final String statusRunning;
  final String statusComplete;
  final String statusError;
  final String footerBg;
  final String footerFg;
  final String border;

  static const dark = ConsoleTheme(
    name: 'dark',
    reset: '\x1b[0m',
    bold: '\x1b[1m',
    dim: '\x1b[2m',
    headerBg: '\x1b[48;5;236m',
    headerFg: '\x1b[38;5;255m',
    accent: '\x1b[38;5;75m',
    text: '\x1b[38;5;252m',
    muted: '\x1b[38;5;244m',
    selectionBg: '\x1b[48;5;24m',
    selectionFg: '\x1b[38;5;255m',
    statusRunning: '\x1b[38;5;214m',
    statusComplete: '\x1b[38;5;82m',
    statusError: '\x1b[38;5;196m',
    footerBg: '\x1b[48;5;235m',
    footerFg: '\x1b[38;5;250m',
    border: '\x1b[38;5;240m',
  );

  static const light = ConsoleTheme(
    name: 'light',
    reset: '\x1b[0m',
    bold: '\x1b[1m',
    dim: '\x1b[2m',
    headerBg: '\x1b[48;5;254m',
    headerFg: '\x1b[38;5;232m',
    accent: '\x1b[38;5;26m',
    text: '\x1b[38;5;235m',
    muted: '\x1b[38;5;243m',
    selectionBg: '\x1b[48;5;153m',
    selectionFg: '\x1b[38;5;232m',
    statusRunning: '\x1b[38;5;166m',
    statusComplete: '\x1b[38;5;28m',
    statusError: '\x1b[38;5;160m',
    footerBg: '\x1b[48;5;254m',
    footerFg: '\x1b[38;5;236m',
    border: '\x1b[38;5;249m',
  );

  static ConsoleTheme resolve(ThemePreference preference) {
    switch (preference) {
      case ThemePreference.light:
        return light;
      case ThemePreference.dark:
        return dark;
      case ThemePreference.auto:
        return _detectTheme();
    }
  }

  static ConsoleTheme _detectTheme() {
    final colorFgBg = Platform.environment['COLORFGBG'];
    if (colorFgBg != null && colorFgBg.isNotEmpty) {
      final parts = colorFgBg.split(';');
      final bg = int.tryParse(parts.last.trim());
      if (bg != null) {
        // Standard ANSI light background indices: 7 (white) or 15 (bright white).
        if (bg == 7 || bg == 15) {
          return light;
        }
        return dark;
      }
    }
    return dark;
  }
}
