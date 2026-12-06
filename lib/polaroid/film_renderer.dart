import 'dart:io';

import 'package:flutter/foundation.dart';

import '../film.dart';
import '../profiles.dart';
import '../scanner/pipeline.dart';
import '../scanner/raster.dart';

Future<Uint8List> renderFilmPreview(
  String path,
  String profileId,
  double intensity,
) =>
    compute(_preview, <Object>[path, profileId, intensity]);

Future<String> renderFilmFile(
  String source,
  String destination,
  String profileId,
  double intensity,
) =>
    compute(_renderFile, <Object>[
      source,
      destination,
      profileId,
      intensity,
    ]);

Uint8List _preview(List<Object> args) {
  final original = resizeToMaxSide(decodeFileRgb(args[0] as String), 900);
  final filtered = applyFilm(
    original,
    _profile(args[1] as String),
    intensity: args[2] as double,
  );
  return encodeJpg(filtered, 88);
}

String _renderFile(List<Object> args) {
  final original = decodeFileRgb(args[0] as String);
  final filtered = applyFilm(
    original,
    _profile(args[2] as String),
    intensity: args[3] as double,
  );
  File(args[1] as String).writeAsBytesSync(encodeJpg(filtered, 95));
  return args[1] as String;
}

FilmProfile _profile(String id) =>
    filmById(id) ?? (throw FormatException('Unknown film profile: $id'));
