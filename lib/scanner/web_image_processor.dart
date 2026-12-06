import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'filters.dart';
import 'quad.dart';
import 'raster.dart';
import 'warp.dart';

const maxWebImageSide = 2600;

Rgb decodeWebImage(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw const FormatException('Could not decode this image.');
  }
  final oriented = img.bakeOrientation(decoded);
  final rgb = oriented.hasAlpha
      ? img.Image(
          width: oriented.width, height: oriented.height, numChannels: 3)
      : oriented;
  if (oriented.hasAlpha) {
    img.fill(rgb, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(rgb, oriented);
  }
  return Rgb(
    rgb.width,
    rgb.height,
    Uint8List.fromList(rgb.getBytes(order: img.ChannelOrder.rgb)),
  );
}

Uint8List normalizeWebImage(Uint8List bytes) {
  final resized = resizeToMaxSide(decodeWebImage(bytes), maxWebImageSide);
  return encodeWebJpeg(resized);
}

Uint8List renderWebPage(
  Uint8List originalBytes, {
  required ScanFilter filter,
  required int turns,
  required bool autoCrop,
  double brightness = 0,
  double contrast = 1,
  double sharpness = 0,
}) {
  var image = resizeToMaxSide(decodeWebImage(originalBytes), maxWebImageSide);
  if (autoCrop) {
    final detected = detectQuadRgb(image);
    if (detected != null) {
      image = warpQuad(image, quadToPixels(detected, image.w, image.h));
    }
  }
  image = applyFilter(image, filter);
  image = applyPageAdjustments(
    image,
    brightness: brightness,
    contrast: contrast,
    sharpness: sharpness,
  );
  return encodeWebJpeg(rotateQuarters(image, turns));
}

Uint8List encodeWebJpeg(Rgb image, {int quality = 90}) {
  final raster = img.Image.fromBytes(
    width: image.w,
    height: image.h,
    bytes: image.data.buffer,
    numChannels: 3,
  );
  return Uint8List.fromList(img.encodeJpg(raster, quality: quality));
}
