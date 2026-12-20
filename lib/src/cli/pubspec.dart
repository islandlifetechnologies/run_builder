// ignore_for_file: prefer_single_quotes

import 'package:embed_annotation/embed_annotation.dart';

part 'pubspec.g.dart';

@EmbedLiteral('/pubspec.yaml')
const Map<String, dynamic> pubspec = _$pubspec;
