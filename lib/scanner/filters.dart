import 'dart:math' as math;
import 'dart:typed_data';

import 'raster.dart';

enum ScanFilter { original, magic, bright, bw, photocopy, gray }

const filterLabels = <ScanFilter, String>{
  ScanFilter.original: 'Original',
  ScanFilter.magic: 'Magic',
  ScanFilter.bright: 'Brighten',
  ScanFilter.bw: 'B&W',
  ScanFilter.photocopy: 'Photocopy',
  ScanFilter.gray: 'Gray',
};

/// Per-pixel estimate of the paper brightness. This is what removes shadows and
/// uneven lighting: dividing the image by it flattens the illumination.
/// Method: average into coarse cells, take a local max (erases dark text and
/// thin strokes, leaving the paper level), blur, then bilinearly upsample.
Uint8List _paperLevel(GrayImg g) {
  final w = g.w, h = g.h;
  final f = math.max(1, math.max(w, h) ~/ 200);
  final sw = (w + f - 1) ~/ f, sh = (h + f - 1) ~/ f;

  var cells = Float32List(sw * sh);
  for (var cy = 0; cy < sh; cy++) {
    for (var cx = 0; cx < sw; cx++) {
      var sum = 0, n = 0;
      final y1 = math.min(h, (cy + 1) * f), x1 = math.min(w, (cx + 1) * f);
      for (var y = cy * f; y < y1; y++) {
        for (var x = cx * f; x < x1; x++) {
          sum += g.data[y * w + x];
          n++;
        }
      }
      cells[cy * sw + cx] = sum / n;
    }
  }

  Float32List maxFilter(Float32List s, int r) {
    final tmp = Float32List(sw * sh), out = Float32List(sw * sh);
    for (var y = 0; y < sh; y++) {
      for (var x = 0; x < sw; x++) {
        var m = 0.0;
        for (var xx = math.max(0, x - r); xx <= math.min(sw - 1, x + r); xx++) {
          m = math.max(m, s[y * sw + xx]);
        }
        tmp[y * sw + x] = m;
      }
    }
    for (var y = 0; y < sh; y++) {
      for (var x = 0; x < sw; x++) {
        var m = 0.0;
        for (var yy = math.max(0, y - r); yy <= math.min(sh - 1, y + r); yy++) {
          m = math.max(m, tmp[yy * sw + x]);
        }
        out[y * sw + x] = m;
      }
    }
    return out;
  }

  Float32List boxBlur(Float32List s, int r) {
    final tmp = Float32List(sw * sh), out = Float32List(sw * sh);
    for (var y = 0; y < sh; y++) {
      for (var x = 0; x < sw; x++) {
        var sum = 0.0;
        var n = 0;
        for (var xx = math.max(0, x - r); xx <= math.min(sw - 1, x + r); xx++) {
          sum += s[y * sw + xx];
          n++;
        }
        tmp[y * sw + x] = sum / n;
      }
    }
    for (var y = 0; y < sh; y++) {
      for (var x = 0; x < sw; x++) {
        var sum = 0.0;
        var n = 0;
        for (var yy = math.max(0, y - r); yy <= math.min(sh - 1, y + r); yy++) {
          sum += tmp[yy * sw + x];
          n++;
        }
        out[y * sw + x] = sum / n;
      }
    }
    return out;
  }

  cells = maxFilter(cells, 3);
  cells = boxBlur(cells, 3);
  cells = boxBlur(cells, 2);

  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    final gy = math.max(0.0, (y + 0.5) / f - 0.5);
    final y0 = math.min(sh - 1, gy.floor());
    final y1 = math.min(sh - 1, y0 + 1);
    final wy = gy - y0;
    for (var x = 0; x < w; x++) {
      final gx = math.max(0.0, (x + 0.5) / f - 0.5);
      final x0 = math.min(sw - 1, gx.floor());
      final x1 = math.min(sw - 1, x0 + 1);
      final wx = gx - x0;
      final top = cells[y0 * sw + x0] +
          (cells[y0 * sw + x1] - cells[y0 * sw + x0]) * wx;
      final bot = cells[y1 * sw + x0] +
          (cells[y1 * sw + x1] - cells[y1 * sw + x0]) * wx;
      out[y * w + x] = (top + (bot - top) * wy + 0.5).toInt();
    }
  }
  return out;
}

Uint8List _lut(double Function(double) fn) {
  final l = Uint8List(256);
  for (var i = 0; i < 256; i++) {
    l[i] = (fn(i / 255.0).clamp(0.0, 1.0) * 255 + 0.5).toInt();
  }
  return l;
}

double _smooth(double x, double a, double b) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

Rgb applyFilter(Rgb src, ScanFilter filter) {
  if (filter == ScanFilter.original) return src;

  final gray = toGray(src);
  final paper = _paperLevel(gray);
  final out = Rgb(src.w, src.h);
  final n = src.w * src.h;
  final sd = src.data, od = out.data;

  // 256 * 255 / paper, with a floor so very dark areas don't explode.
  final scale = Int32List(256);
  for (var p = 0; p < 256; p++) {
    scale[p] = (255 * 256 / math.max(p, 70)).round();
  }

  if (filter == ScanFilter.magic || filter == ScanFilter.bright) {
    final curve = filter == ScanFilter.magic
        ? _lut((x) => (x - 0.5) * 1.12 + 0.5)
        : _lut((x) => math.pow((x - 0.5) * 1.08 + 0.5, 0.78).toDouble());
    for (var i = 0, j = 0; i < n; i++, j += 3) {
      final s = scale[paper[i]];
      for (var c = 0; c < 3; c++) {
        final v = (sd[j + c] * s) >> 8;
        od[j + c] = curve[v > 255 ? 255 : v];
      }
    }
    return out;
  }

  // The rest work on illumination-flattened grayscale.
  final Uint8List curve;
  switch (filter) {
    case ScanFilter.bw: // soft threshold, clean binary look
      curve = _lut((x) => _smooth(x, 150 / 255, 205 / 255));
      break;
    case ScanFilter.photocopy: // punchy levels, keeps some gray like a copier
      curve = _lut((x) => (x - 110 / 255) / ((200 - 110) / 255));
      break;
    default: // gray
      curve = _lut((x) => (x - 55 / 255) / ((235 - 55) / 255));
  }
  for (var i = 0, j = 0; i < n; i++, j += 3) {
    var v = (gray.data[i] * scale[paper[i]]) >> 8;
    if (v > 255) v = 255;
    final o = curve[v];
    od[j] = o;
    od[j + 1] = o;
    od[j + 2] = o;
  }
  return out;
}

Rgb applyPageAdjustments(
  Rgb source, {
  double brightness = 0,
  double contrast = 1,
  double sharpness = 0,
}) {
  if (brightness == 0 && contrast == 1 && sharpness == 0) return source;
  final blurred = sharpness == 0 ? null : _blurRgb(source);
  final output = Rgb(source.w, source.h);
  for (var y = 0; y < source.h; y++) {
    for (var x = 0; x < source.w; x++) {
      final index = (y * source.w + x) * 3;
      for (var channel = 0; channel < 3; channel++) {
        final original = source.data[index + channel].toDouble();
        final sharpened = blurred == null
            ? 0
            : (original - blurred.data[index + channel]) * sharpness;
        final value = (original - 127.5) * contrast +
            127.5 +
            brightness * 255 +
            sharpened;
        output.data[index + channel] = value.round().clamp(0, 255).toInt();
      }
    }
  }
  return output;
}

Rgb _blurRgb(Rgb source) {
  final output = Rgb(source.w, source.h);
  for (var y = 0; y < source.h; y++) {
    for (var x = 0; x < source.w; x++) {
      final index = (y * source.w + x) * 3;
      var samples = 0;
      var red = 0, green = 0, blue = 0;
      for (var yy = math.max(0, y - 1);
          yy <= math.min(source.h - 1, y + 1);
          yy++) {
        for (var xx = math.max(0, x - 1);
            xx <= math.min(source.w - 1, x + 1);
            xx++) {
          final neighbor = (yy * source.w + xx) * 3;
          red += source.data[neighbor];
          green += source.data[neighbor + 1];
          blue += source.data[neighbor + 2];
          samples++;
        }
      }
      output.data[index] = red ~/ samples;
      output.data[index + 1] = green ~/ samples;
      output.data[index + 2] = blue ~/ samples;
    }
  }
  return output;
}
