import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:doc_scanner/scanner/filters.dart';
import 'package:doc_scanner/scanner/raster.dart';

void main() {
  test('page adjustments apply brightness and contrast', () {
    final source = Rgb(1, 1, Uint8List.fromList([100, 120, 140]));

    expect(applyPageAdjustments(source), same(source));
    final brighter = applyPageAdjustments(source, brightness: 0.1);
    final lowerContrast = applyPageAdjustments(source, contrast: 0.5);

    expect(brighter.data[0], greaterThan(source.data[0]));
    expect(lowerContrast.data[0], greaterThan(source.data[0]));
    expect(lowerContrast.data[2], lessThan(source.data[2]));
  });

  test('sharpness emphasizes edges without exceeding channel range', () {
    final source = Rgb(3, 3, Uint8List.fromList(List.filled(27, 100)));
    source.data.setRange(12, 15, [250, 250, 250]);

    final sharpened = applyPageAdjustments(source, sharpness: 1);

    expect(sharpened.data[12], 255);
    expect(sharpened.data.every((channel) => channel <= 255), isTrue);
  });
}
