import 'package:run_builder/src/cli/cli_args.dart';
import 'package:test/test.dart';

void main() {
  const parser = CliArgsParser();

  test('CliArgsParser defaults', () {
    final opts = parser.parse(const []);
    expect(opts.autorun, isNull);
    expect(opts.configPath, isNull);
    expect(opts.exit, isFalse);
    expect(opts.showHelp, isFalse);
    expect(opts.showVersion, isFalse);
  });

  test('parses --help, --version, --config/-c, and --autorun/--no-autorun', () {
    final help = parser.parse(['-h']);
    expect(help.showHelp, isTrue);

    final version = parser.parse(['-v']);
    expect(version.showVersion, isTrue);

    final cfg = parser.parse(['-c', 'custom.yaml', '--autorun']);
    expect(cfg.configPath, 'custom.yaml');
    expect(cfg.autorun, isTrue);

    final noAuto = parser.parse(['--config=other.yaml', '--no-autorun']);
    expect(noAuto.configPath, 'other.yaml');
    expect(noAuto.autorun, isFalse);

    expect(parser.parse(['--exit']).exit, isTrue);
    expect(parser.parse(['-e']).exit, isTrue);
  });

  test('rejects removed or unknown flags and positional arguments', () {
    expect(() => parser.parse(['--package', 'a']), throwsFormatException);
    expect(() => parser.parse(['--theme', 'dark']), throwsFormatException);
    expect(() => parser.parse(['--port', '8080']), throwsFormatException);
    expect(() => parser.parse(['--path', '.']), throwsFormatException);
    expect(() => parser.parse(['extra_arg']), throwsFormatException);
  });
}
