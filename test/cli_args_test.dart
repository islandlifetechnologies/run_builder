import 'package:run_builder/src/cli/cli_args.dart';
import 'package:test/test.dart';

void main() {
  final parser = CliArgsParser();
  group('CliArgsParser', () {
    test('defaults', () {
      final opts = parser.parse([]);
      expect(opts.showHelp, isFalse);
      expect(opts.showVersion, isFalse);
      expect(opts.path, '.');
      expect(opts.theme, ThemePreference.auto);
      expect(opts.packages, isEmpty);
      expect(opts.port, 0);
      expect(opts.maxWidth, 120);
    });

    test('parses help and version flags', () {
      expect(parser.parse(['--help']).showHelp, isTrue);
      expect(parser.parse(['-h']).showHelp, isTrue);
      expect(parser.parse(['--version']).showVersion, isTrue);
      expect(parser.parse(['-v']).showVersion, isTrue);
    });

    test('parses path, theme, and multiple packages', () {
      final opts = parser.parse([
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
        '--max-width',
        '100',
      ]);
      expect(opts.path, '/tmp/workspace');
      expect(opts.theme, ThemePreference.light);
      expect(opts.packages, ['pkg_a', 'pkg_b']);
      expect(opts.port, 9090);
      expect(opts.maxWidth, 100);
    });

    test('parses max-width -1 for full width and -w shorthand', () {
      expect(parser.parse(['--max-width', '-1']).maxWidth, -1);
      expect(parser.parse(['-w', '-1']).maxWidth, -1);
      expect(parser.parse(['-w', '160']).maxWidth, 160);
    });

    test('throws on invalid max-width', () {
      expect(() => parser.parse(['--max-width', '0']), throwsFormatException);
      expect(() => parser.parse(['--max-width', '-2']), throwsFormatException);
      expect(
        () => parser.parse(['--max-width', 'wide']),
        throwsFormatException,
      );
    });

    test('throws on invalid theme', () {
      expect(() => parser.parse(['--theme', 'neon']), throwsFormatException);
    });
  });
}
