import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:doc_scanner/film.dart';
import 'package:doc_scanner/polaroid/aspect_crop_screen.dart';
import 'package:doc_scanner/polaroid/frame.dart';
import 'package:doc_scanner/profiles.dart';
import 'package:doc_scanner/scanner/export.dart';
import 'package:doc_scanner/scanner/pipeline.dart';
import 'package:doc_scanner/scanner/raster.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('frame catalog decodes all bundled frame definitions', () async {
    final catalog = PolaroidFrame.decodeCatalog(
      await rootBundle.loadString('assets/frames.json'),
    );

    expect(catalog, hasLength(6));
    expect(catalog.map((frame) => frame.id).toSet(), hasLength(6));
    expect(
        catalog
            .firstWhere((frame) => frame.id == 'instaxWide')
            .photoAspectRatio,
        greaterThan(1));
  });

  test('crop photo snaps back when dragged beyond the frame', () {
    final frame = Rect.fromLTWH(100, 100, 200, 100);
    final snapped = snapImageRectToFrame(
      Rect.fromLTWH(500, 500, 400, 300),
      frame,
    );

    expect(snapped.left, frame.left);
    expect(snapped.top, frame.top);
    expect(snapped.right, greaterThanOrEqualTo(frame.right));
    expect(snapped.bottom, greaterThanOrEqualTo(frame.bottom));
  });

  test('crop photo stays inside when dragged beyond the opposite edges', () {
    final frame = Rect.fromLTWH(100, 100, 200, 100);
    final snapped = snapImageRectToFrame(
      Rect.fromLTWH(-500, -400, 400, 300),
      frame,
    );

    expect(snapped.left, lessThanOrEqualTo(frame.left));
    expect(snapped.top, lessThanOrEqualTo(frame.top));
    expect(snapped.right, frame.right);
    expect(snapped.bottom, frame.bottom);
  });

  test('crop photo enlarges to cover the frame before snapping', () {
    final frame = Rect.fromLTWH(100, 100, 200, 100);
    final snapped = snapImageRectToFrame(
      Rect.fromLTWH(250, 200, 100, 50),
      frame,
    );

    expect(snapped, frame);
  });

  test('crop bounds tolerate fractional pixels at the image edge', () {
    final bounded = clampCropRectToImage(
      const Rect.fromLTRB(-0.25, 4.5, 120.25, 99.75),
      const Size(120, 100),
    );

    expect(bounded, const Rect.fromLTRB(0, 4.5, 120, 99.75));
    expect(
      clampCropRectToImage(
        const Rect.fromLTRB(-2, 4, 120, 99),
        const Size(120, 100),
      ),
      isNull,
    );
  });

  test('film intensity zero leaves input unchanged and profile adds a look',
      () {
    final source = Rgb(4, 4)..data.fillRange(0, 48, 0);
    final profile = filmById('polaroid600')!;

    expect(applyFilm(source, profile, intensity: 0), same(source));
    final filtered = applyFilm(source, profile);
    expect(filtered.data.any((channel) => channel > 0), isTrue);
  });

  test('converting a transparent PNG to JPG uses a white background', () {
    final transparent = img.Image(width: 1, height: 1, numChannels: 4)
      ..setPixelRgba(0, 0, 0, 0, 0, 0);
    final jpg = Exporter.imageAsJpg(
      Uint8List.fromList(img.encodePng(transparent)),
    );
    final decoded = img.decodeJpg(jpg)!;

    expect(decoded.getPixel(0, 0).r, greaterThan(245));
    expect(decoded.getPixel(0, 0).g, greaterThan(245));
    expect(decoded.getPixel(0, 0).b, greaterThan(245));
  });

  test('RGB page pipeline composites transparent pixels over white', () async {
    final directory = await Directory.systemTemp.createTemp('polaroid-alpha-');
    final path = '${directory.path}${Platform.pathSeparator}transparent.png';
    try {
      final transparent = img.Image(width: 1, height: 1, numChannels: 4)
        ..setPixelRgba(0, 0, 0, 0, 0, 0);
      await File(path).writeAsBytes(img.encodePng(transparent));

      expect(decodeFileRgb(path).data, [255, 255, 255]);
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
