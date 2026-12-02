import 'package:run_builder/src/cli/cli_args.dart';
import 'package:test/test.dart';

void main() {
  group('CliArgsParser', () {
    test('defaults', () {
      final opts = CliArgsParser.parse([]);
      expect(opts.showHelp, isFalse);
      expect(opts.showVersion, isFalse);
      expect(opts.path, '.');
      expect(opts.theme, ThemePreference.auto);
      expect(opts.packages, isEmpty);
      expect(opts.port, 8080);
    });

    test('parses help and version flags', () {
      expect(CliArgsParser.parse(['--help']).showHelp, isTrue);
      expect(CliArgsParser.parse(['-h']).showHelp, isTrue);
      expect(CliArgsParser.parse(['--version']).showVersion, isTrue);
      expect(CliArgsParser.parse(['-v']).showVersion, isTrue);
    });

    test('parses path, theme, and multiple packages', () {
      final opts = CliArgsParser.parse([
        '--path',
        '/tmp/workspace',
        '--theme',
        'light',
        '-P',
        'pkg_a',
        '--package',
        'pkg_b',
        '--port',
        '9090',
      ]);
      expect(opts.path, '/tmp/workspace');
      expect(opts.theme, ThemePreference.light);
      expect(opts.packages, ['pkg_a', 'pkg_b']);
      expect(opts.port, 9090);
    });

    test('throws on invalid theme', () {
      expect(
        () => CliArgsParser.parse(['--theme', 'neon']),
        throwsFormatException,
      );
    });
  });
}
