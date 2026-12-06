import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'filters.dart';
import 'quad.dart';
import 'raster.dart';
import 'warp.dart';

/// Glue between the pure-Dart scanner core and Flutter: decoding/encoding with
/// package:image and running the heavy work on background isolates.

class Captured {
  const Captured(this.path, this.w, this.h, this.quad, this.detected);
  final String path; // orientation-corrected JPEG, max 2600 px
  final int w;
  final int h;
  final List<double> quad; // normalised tl,tr,br,bl
  final bool
      detected; // false = fallback rectangle, nothing page-like was found
}

Rgb decodeFileRgb(String path) {
  final im = img.decodeImage(File(path).readAsBytesSync());
  if (im == null) throw Exception('Could not read this image');
  final baked = img.bakeOrientation(im);
  final rgb = baked.hasAlpha
      ? img.Image(width: baked.width, height: baked.height, numChannels: 3)
      : baked;
  if (baked.hasAlpha) {
    img.fill(rgb, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(rgb, baked);
  }
  return Rgb(
    rgb.width,
    rgb.height,
    Uint8List.fromList(rgb.getBytes(order: img.ChannelOrder.rgb)),
  );
}

img.Image _toImage(Rgb r) => img.Image.fromBytes(
      width: r.w,
      height: r.h,
      bytes: r.data.buffer,
      numChannels: 3,
    );

Uint8List encodeJpg(Rgb r, int quality) =>
    Uint8List.fromList(img.encodeJpg(_toImage(r), quality: quality));

Uint8List encodePng(Rgb r) => Uint8List.fromList(img.encodePng(_toImage(r)));

// ---- capture ---------------------------------------------------------------

Future<Captured> processCapture(String src, String dst) =>
    compute(_processCapture, [src, dst]);

Captured _processCapture(List<String> a) {
  final rgb = resizeToMaxSide(decodeFileRgb(a[0]), 2600);
  File(a[1]).writeAsBytesSync(encodeJpg(rgb, 92));
  final q = detectQuadRgb(rgb);
  return Captured(a[1], rgb.w, rgb.h, q ?? insetQuad(), q != null);
}

// ---- crop -> flat page -----------------------------------------------------

Future<String> warpToFile(String raw, List<double> quad, String dst) =>
    compute(_warp, <Object>[raw, quad, dst]);

String _warp(List<Object> a) {
  final rgb = decodeFileRgb(a[0] as String);
  final q = (a[1] as List).cast<double>();
  final flat = warpQuad(rgb, quadToPixels(q, rgb.w, rgb.h));
  File(a[2] as String).writeAsBytesSync(encodeJpg(flat, 95));
  return a[2] as String;
}

// ---- filters ---------------------------------------------------------------

Future<List<Uint8List>> renderThumbs(String path) => compute(_thumbs, path);

List<Uint8List> _thumbs(String path) {
  final small = resizeToMaxSide(decodeFileRgb(path), 260);
  return [
    for (final f in ScanFilter.values) encodeJpg(applyFilter(small, f), 80),
  ];
}

Future<Uint8List> renderPreview(
  String path,
  int filter,
  int turns,
  int maxSide,
  List<double> adjustments,
) =>
    compute(_preview, <Object>[path, filter, turns, maxSide, adjustments]);

Uint8List _preview(List<Object> a) {
  var rgb = resizeToMaxSide(decodeFileRgb(a[0] as String), a[3] as int);
  rgb = rotateQuarters(
    applyFilter(rgb, ScanFilter.values[a[1] as int]),
    a[2] as int,
  );
  final adjustments = (a[4] as List).cast<double>();
  rgb = applyPageAdjustments(
    rgb,
    brightness: adjustments[0],
    contrast: adjustments[1],
    sharpness: adjustments[2],
  );
  return encodeJpg(rgb, 85);
}

Future<String> finalizePage(
  String path,
  int filter,
  int turns,
  String dst,
  List<double> adjustments,
) =>
    compute(_finalize, <Object>[path, filter, turns, dst, adjustments]);

String _finalize(List<Object> a) {
  var rgb = decodeFileRgb(a[0] as String);
  rgb = rotateQuarters(
    applyFilter(rgb, ScanFilter.values[a[1] as int]),
    a[2] as int,
  );
  final adjustments = (a[4] as List).cast<double>();
  rgb = applyPageAdjustments(
    rgb,
    brightness: adjustments[0],
    contrast: adjustments[1],
    sharpness: adjustments[2],
  );
  File(a[3] as String).writeAsBytesSync(encodeJpg(rgb, 90));
  return a[3] as String;
}

// ---- export helpers --------------------------------------------------------

Future<Uint8List> pageToPng(String path) => compute(_pageToPng, path);
Uint8List _pageToPng(String path) => encodePng(decodeFileRgb(path));

Future<Uint8List> longImage(List<String> pages, bool png) =>
    compute(_long, <Object>[pages, png]);

Uint8List _long(List<Object> a) {
  final pages = (a[0] as List).cast<String>();
  final stacked = stackVertically([for (final p in pages) decodeFileRgb(p)]);
  if (stacked.h > 60000) {
    throw Exception(
      'The long image would be ${stacked.h}px tall. Export fewer pages.',
    );
  }
  return (a[1] as bool) ? encodePng(stacked) : encodeJpg(stacked, 88);
}
