import 'dart:io';

import 'package:run_builder/src/config/schema_builder.dart';

void main(List<String> args) {
  final encoded = encodeRunBuilderSchema();
  if (args.contains('--stdout')) {
    stdout.write(encoded);
    return;
  }
  const outputPath = 'lib/src/config/run_builder.schema.json';
  File(outputPath).writeAsStringSync(encoded);
  stdout.writeln('Generated $outputPath');
}
