import 'dart:typed_data';

import 'package:doc_scanner/scanner/filters.dart';
import 'package:doc_scanner/scanner/web_image_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('normalizes uploaded images to bounded JPEG dimensions', () {
    final source = img.Image(width: 40, height: 24);
    img.fill(source, color: img.ColorRgb8(240, 240, 240));
    final normalized = normalizeWebImage(
      Uint8List.fromList(img.encodePng(source)),
    );
    final decoded = img.decodeJpg(normalized);

    expect(decoded, isNotNull);
    expect(decoded!.width, 40);
    expect(decoded.height, 24);
  });

  test('rendering rotates the page and rejects invalid image data', () {
    final source = img.Image(width: 12, height: 8);
    img.fill(source, color: img.ColorRgb8(230, 230, 230));
    final rendered = renderWebPage(
      Uint8List.fromList(img.encodePng(source)),
      filter: ScanFilter.original,
      turns: 1,
      autoCrop: false,
    );
    final decoded = img.decodeJpg(rendered);

    expect(decoded, isNotNull);
    expect(decoded!.width, 8);
    expect(decoded.height, 12);
    expect(
      () => normalizeWebImage(Uint8List.fromList([1, 2, 3])),
      throwsFormatException,
    );
  });
}
