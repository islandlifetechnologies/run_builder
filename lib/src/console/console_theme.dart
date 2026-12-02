import 'dart:io';

import '../cli/cli_args.dart';

class const ConsoleTheme({
    required final String accent,
    required final String bold,
    required final String border,
    required final String dim,
    required final String footerBg,
    required final String footerFg,
    required final String headerBg,
    required final String headerFg,
    required final String muted,
    required final String name,
    required final String reset,
    required final String selectionBg,
    required final String selectionFg,
    required final String statusComplete,
    required final String statusError,
    required final String statusRunning,
    required final String text,
  }) {
  static const dark = ConsoleTheme(
    accent: '\x1b[38;5;75m',
    bold: '\x1b[1m',
    border: '\x1b[38;5;240m',
    dim: '\x1b[2m',
    footerBg: '\x1b[48;5;235m',
    footerFg: '\x1b[38;5;250m',
    headerBg: '\x1b[48;5;236m',
    headerFg: '\x1b[38;5;255m',
    muted: '\x1b[38;5;244m',
    name: 'dark',
    reset: '\x1b[0m',
    selectionBg: '\x1b[48;5;24m',
    selectionFg: '\x1b[38;5;255m',
    statusComplete: '\x1b[38;5;82m',
    statusError: '\x1b[38;5;196m',
    statusRunning: '\x1b[38;5;214m',
    text: '\x1b[38;5;252m',
  );

  static const light = ConsoleTheme(
    accent: '\x1b[38;5;26m',
    bold: '\x1b[1m',
    border: '\x1b[38;5;249m',
    dim: '\x1b[2m',
    footerBg: '\x1b[48;5;254m',
    footerFg: '\x1b[38;5;236m',
    headerBg: '\x1b[48;5;254m',
    headerFg: '\x1b[38;5;232m',
    muted: '\x1b[38;5;243m',
    name: 'light',
    reset: '\x1b[0m',
    selectionBg: '\x1b[48;5;153m',
    selectionFg: '\x1b[38;5;232m',
    statusComplete: '\x1b[38;5;28m',
    statusError: '\x1b[38;5;160m',
    statusRunning: '\x1b[38;5;166m',
    text: '\x1b[38;5;235m',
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
