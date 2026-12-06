import 'dart:math' as math;
import 'dart:typed_data';

/// Minimal RGB raster: 3 bytes per pixel, row-major, no padding.
/// Everything in lib/scanner is pure Dart (no Flutter, no packages) so it runs
/// inside isolates and can be unit-tested with plain `dart run`.
class Rgb {
  Rgb(this.w, this.h, [Uint8List? data]) : data = data ?? Uint8List(w * h * 3);
  final int w;
  final int h;
  final Uint8List data;
}

class GrayImg {
  GrayImg(this.w, this.h, this.data);
  final int w;
  final int h;
  final Uint8List data;
}

GrayImg toGray(Rgb s) {
  final n = s.w * s.h;
  final out = Uint8List(n);
  final d = s.data;
  for (var i = 0, j = 0; i < n; i++, j += 3) {
    out[i] = (d[j] * 77 + d[j + 1] * 150 + d[j + 2] * 29) >> 8;
  }
  return GrayImg(s.w, s.h, out);
}

Rgb _boxDown(Rgb s, int f) {
  final nw = s.w ~/ f, nh = s.h ~/ f;
  final out = Rgb(nw, nh);
  final area = f * f;
  for (var y = 0; y < nh; y++) {
    for (var x = 0; x < nw; x++) {
      var r = 0, g = 0, b = 0;
      for (var yy = 0; yy < f; yy++) {
        var i = ((y * f + yy) * s.w + x * f) * 3;
        for (var xx = 0; xx < f; xx++) {
          r += s.data[i];
          g += s.data[i + 1];
          b += s.data[i + 2];
          i += 3;
        }
      }
      final o = (y * nw + x) * 3;
      out.data[o] = r ~/ area;
      out.data[o + 1] = g ~/ area;
      out.data[o + 2] = b ~/ area;
    }
  }
  return out;
}

/// Bilinear resize. Large reductions are box-averaged first to avoid aliasing.
Rgb resizeBilinear(Rgb src, int newW, int newH) {
  final nw = math.max(1, newW), nh = math.max(1, newH);
  var s = src;
  final f = math.min(src.w / nw, src.h / nh).floor();
  if (f >= 2) s = _boxDown(src, f);

  final out = Rgb(nw, nh);
  final sx = s.w / nw, sy = s.h / nh;
  final sd = s.data, od = out.data;
  for (var y = 0; y < nh; y++) {
    final fy = math.max(0.0, (y + 0.5) * sy - 0.5);
    final y0 = math.min(s.h - 1, fy.floor());
    final y1 = math.min(s.h - 1, y0 + 1);
    final wy = fy - y0;
    for (var x = 0; x < nw; x++) {
      final fx = math.max(0.0, (x + 0.5) * sx - 0.5);
      final x0 = math.min(s.w - 1, fx.floor());
      final x1 = math.min(s.w - 1, x0 + 1);
      final wx = fx - x0;
      final i00 = (y0 * s.w + x0) * 3, i10 = (y0 * s.w + x1) * 3;
      final i01 = (y1 * s.w + x0) * 3, i11 = (y1 * s.w + x1) * 3;
      final o = (y * nw + x) * 3;
      for (var c = 0; c < 3; c++) {
        final top = sd[i00 + c] + (sd[i10 + c] - sd[i00 + c]) * wx;
        final bot = sd[i01 + c] + (sd[i11 + c] - sd[i01 + c]) * wx;
        od[o + c] = (top + (bot - top) * wy + 0.5).toInt();
      }
    }
  }
  return out;
}

Rgb resizeToMaxSide(Rgb s, int maxSide) {
  final m = math.max(s.w, s.h);
  if (m <= maxSide) return s;
  final k = maxSide / m;
  return resizeBilinear(s, (s.w * k).round(), (s.h * k).round());
}

/// Rotates clockwise by [turns] * 90 degrees.
Rgb rotateQuarters(Rgb s, int turns) {
  final t = ((turns % 4) + 4) % 4;
  if (t == 0) return s;
  final ow = (t == 2) ? s.w : s.h;
  final oh = (t == 2) ? s.h : s.w;
  final out = Rgb(ow, oh);
  for (var y = 0; y < s.h; y++) {
    for (var x = 0; x < s.w; x++) {
      int dx, dy;
      if (t == 1) {
        dx = s.h - 1 - y;
        dy = x;
      } else if (t == 2) {
        dx = s.w - 1 - x;
        dy = s.h - 1 - y;
      } else {
        dx = y;
        dy = s.w - 1 - x;
      }
      final si = (y * s.w + x) * 3, di = (dy * ow + dx) * 3;
      out.data[di] = s.data[si];
      out.data[di + 1] = s.data[si + 1];
      out.data[di + 2] = s.data[si + 2];
    }
  }
  return out;
}

/// Rotates a luma grid clockwise by [deg] (0/90/180/270). Used to turn camera
/// frames (sensor orientation) into portrait for the live overlay.
GrayImg rotateGray(Uint8List src, int w, int h, int deg) {
  final d = ((deg % 360) + 360) % 360;
  if (d == 0) return GrayImg(w, h, src);
  final ow = (d == 180) ? w : h;
  final oh = (d == 180) ? h : w;
  final out = Uint8List(ow * oh);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      int dx, dy;
      if (d == 90) {
        dx = h - 1 - y;
        dy = x;
      } else if (d == 180) {
        dx = w - 1 - x;
        dy = h - 1 - y;
      } else {
        dx = y;
        dy = w - 1 - x;
      }
      out[dy * ow + dx] = src[y * w + x];
    }
  }
  return GrayImg(ow, oh, out);
}

/// Scales every page to one common width and stacks them top to bottom.
Rgb stackVertically(List<Rgb> pages, {int maxWidth = 2200}) {
  var width = 1;
  for (final p in pages) {
    width = math.max(width, p.w);
  }
  width = math.min(width, maxWidth);
  final scaled = <Rgb>[];
  var total = 0;
  for (final p in pages) {
    final r = p.w == width
        ? p
        : resizeBilinear(p, width, math.max(1, (p.h * width / p.w).round()));
    scaled.add(r);
    total += r.h;
  }
  final out = Rgb(width, total);
  var row = 0;
  for (final r in scaled) {
    out.data.setRange(row * width * 3, (row + r.h) * width * 3, r.data);
    row += r.h;
  }
  return out;
}

/// Reads (width, height) from a JPEG header without decoding it.
(int, int)? jpegSize(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  var i = 2;
  while (i + 9 < b.length) {
    if (b[i] != 0xFF) {
      i++;
      continue;
    }
    final m = b[i + 1];
    if (m == 0xFF) {
      i++;
      continue;
    }
    if (m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7)) {
      i += 2;
      continue;
    }
    final len = (b[i + 2] << 8) | b[i + 3];
    final isSof = m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC;
    if (isSof) {
      final h = (b[i + 5] << 8) | b[i + 6];
      final w = (b[i + 7] << 8) | b[i + 8];
      return (w, h);
    }
    i += 2 + len;
  }
  return null;
}
