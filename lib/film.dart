import 'dart:math' as math;
import 'dart:typed_data';

import '../scanner/raster.dart';

/// A film look as plain data. Everything is in 0..1 unless noted.
/// Curve lists are flattened control points [x0, y0, x1, y1, ...] sorted by x, from x=0 to x=1.
class FilmProfile {
  const FilmProfile({
    required this.id,
    required this.name,
    this.curveR = _identity,
    this.curveG = _identity,
    this.curveB = _identity,
    this.matrix = const [1, 0, 0, 0, 1, 0, 0, 0, 1],
    this.saturation = 1,
    this.mono = false,
    this.monoTint = const [1, 1, 1],
    this.fade = 0,
    this.fadeColor = const [0.55, 0.62, 0.62],
    this.bloom = 0,
    this.bloomThreshold = 0.72,
    this.bloomRadius = 0.012,
    this.bloomTint = const [1, 0.93, 0.82],
    this.softness = 0,
    this.grain = 0,
    this.grainSize = 0.0012,
    this.vignette = 0,
    this.leaks = const [],
  });

  static const List<double> _identity = [0, 0, 1, 1];

  final String id;
  final String name;
  final List<double> curveR, curveG, curveB;
  final List<double> matrix; // 3x3 row-major, applied after the curves
  final double saturation;
  final bool mono;
  final List<double> monoTint;
  final double fade; // tints the shadows with fadeColor
  final List<double> fadeColor;
  final double bloom, bloomThreshold, bloomRadius;
  final List<double> bloomTint;
  final double softness; // 0..1
  final double grain; // 0..1
  final double grainSize; // fraction of the long side
  final double vignette; // 0..1
  final List<LightLeak> leaks;
}

/// A soft colored glow near an edge, blended with "screen" like light hitting film.
class LightLeak {
  const LightLeak(this.x, this.y, this.radius, this.color, this.strength);
  final double x, y; // 0..1 position
  final double radius; // fraction of the long side
  final List<double> color; // rgb 0..1
  final double strength; // 0..1
}

/// Monotone cubic (Fritsch-Carlson) through the control points, sampled at 256 inputs.
/// Output values are 0..255 floats. Monotone means the curve never overshoots or inverts tones.
Float32List buildCurveLut(List<double> pts) {
  final n = pts.length ~/ 2;
  final xs = [for (var i = 0; i < n; i++) pts[i * 2]];
  final ys = [for (var i = 0; i < n; i++) pts[i * 2 + 1]];
  final d = [
    for (var k = 0; k < n - 1; k++) (ys[k + 1] - ys[k]) / (xs[k + 1] - xs[k]),
  ];
  final m = List<double>.filled(n, 0);
  m[0] = d[0];
  m[n - 1] = d[n - 2];
  for (var k = 1; k < n - 1; k++) {
    m[k] = d[k - 1] * d[k] <= 0 ? 0 : (d[k - 1] + d[k]) / 2;
  }
  for (var k = 0; k < n - 1; k++) {
    if (d[k] == 0) {
      m[k] = 0;
      m[k + 1] = 0;
    } else {
      final a = m[k] / d[k], b = m[k + 1] / d[k];
      final s = a * a + b * b;
      if (s > 9) {
        final t = 3 / math.sqrt(s);
        m[k] = t * a * d[k];
        m[k + 1] = t * b * d[k];
      }
    }
  }
  final lut = Float32List(256);
  var seg = 0;
  for (var i = 0; i < 256; i++) {
    final x = i / 255;
    while (seg < n - 2 && x > xs[seg + 1]) {
      seg++;
    }
    final h = xs[seg + 1] - xs[seg];
    final t = ((x - xs[seg]) / h).clamp(0.0, 1.0);
    final t2 = t * t, t3 = t2 * t;
    final y =
        (2 * t3 - 3 * t2 + 1) * ys[seg] +
        (t3 - 2 * t2 + t) * h * m[seg] +
        (-2 * t3 + 3 * t2) * ys[seg + 1] +
        (t3 - t2) * h * m[seg + 1];
    lut[i] = (y.clamp(0.0, 1.0) * 255).toDouble();
  }
  return lut;
}

double _smoothstep(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Deterministic hash noise in -1..1 for a lattice point.
double _hash(int x, int y, int seed) {
  var n = (x * 374761393 + y * 668265263 + seed * 1442695041) & 0x7FFFFFFF;
  n = ((n ^ (n >> 13)) * 1274126177) & 0x7FFFFFFF;
  n = (n ^ (n >> 16)) & 0x7FFFFFFF;
  return n / 0x3FFFFFFF - 1;
}

/// Value noise: bilinear blend of lattice hashes, so grain stays smooth at any cell size.
double _grainNoise(int x, int y, int cell, int seed) {
  if (cell <= 1) return (_hash(x, y, seed) + _hash(x, y, seed + 977)) * 0.7;
  final fx = x / cell, fy = y / cell;
  final ix = fx.floor(), iy = fy.floor();
  final tx = fx - ix, ty = fy - iy;
  final a = _hash(ix, iy, seed), b = _hash(ix + 1, iy, seed);
  final c = _hash(ix, iy + 1, seed), d = _hash(ix + 1, iy + 1, seed);
  final top = a + (b - a) * tx, bot = c + (d - c) * tx;
  return (top + (bot - top) * ty) * 1.6;
}

Rgb _boxBlurRgb(Rgb s, int r) {
  Rgb pass(Rgb src, bool horizontal) {
    final out = Rgb(src.w, src.h);
    final len = horizontal ? src.w : src.h;
    final lines = horizontal ? src.h : src.w;
    final step = horizontal ? 3 : src.w * 3;
    final lineStep = horizontal ? src.w * 3 : 3;
    final win = 2 * r + 1;
    for (var l = 0; l < lines; l++) {
      final base = l * lineStep;
      for (var c = 0; c < 3; c++) {
        var sum = 0;
        for (var k = -r; k <= r; k++) {
          sum += src.data[base + k.clamp(0, len - 1) * step + c];
        }
        for (var p = 0; p < len; p++) {
          out.data[base + p * step + c] = sum ~/ win;
          final add = (p + r + 1).clamp(0, len - 1),
              sub = (p - r).clamp(0, len - 1);
          sum +=
              src.data[base + add * step + c] - src.data[base + sub * step + c];
        }
      }
    }
    return out;
  }

  return pass(pass(s, true), false);
}

class _BloomMap {
  _BloomMap(this.w, this.h, this.v);
  final int w, h;
  final Float32List v;

  double sample(double u, double vv) {
    final gx = (u * w - 0.5).clamp(0.0, w - 1.0),
        gy = (vv * h - 0.5).clamp(0.0, h - 1.0);
    final x0 = gx.floor(), y0 = gy.floor();
    final x1 = math.min(w - 1, x0 + 1), y1 = math.min(h - 1, y0 + 1);
    final fx = gx - x0, fy = gy - y0;
    final top = v[y0 * w + x0] + (v[y0 * w + x1] - v[y0 * w + x0]) * fx;
    final bot = v[y1 * w + x0] + (v[y1 * w + x1] - v[y1 * w + x0]) * fx;
    return top + (bot - top) * fy;
  }
}

_BloomMap _makeBloom(Rgb base, FilmProfile p) {
  final small = resizeToMaxSide(base, 320);
  final n = small.w * small.h;
  var v = Float32List(n);
  for (var i = 0, j = 0; i < n; i++, j += 3) {
    final l =
        (small.data[j] * 0.2126 +
            small.data[j + 1] * 0.7152 +
            small.data[j + 2] * 0.0722) /
        255;
    v[i] = math.max(0.0, (l - p.bloomThreshold) / (1 - p.bloomThreshold));
  }
  final r = math.max(
    2,
    (p.bloomRadius * math.max(small.w, small.h) * 3).round(),
  );
  Float32List blur(Float32List s, bool horiz) {
    final o = Float32List(n);
    final len = horiz ? small.w : small.h, lines = horiz ? small.h : small.w;
    final step = horiz ? 1 : small.w, lineStep = horiz ? small.w : 1;
    for (var l = 0; l < lines; l++) {
      final base = l * lineStep;
      var sum = 0.0;
      for (var k = -r; k <= r; k++) {
        sum += s[base + k.clamp(0, len - 1) * step];
      }
      for (var q = 0; q < len; q++) {
        o[base + q * step] = sum / (2 * r + 1);
        sum +=
            s[base + (q + r + 1).clamp(0, len - 1) * step] -
            s[base + (q - r).clamp(0, len - 1) * step];
      }
    }
    return o;
  }

  for (var pass = 0; pass < 2; pass++) {
    v = blur(blur(v, true), false);
  }
  return _BloomMap(small.w, small.h, v);
}

/// Applies a film look. [intensity] 0..1 blends between the original and the look
/// (0 returns [src] itself). [seed] makes the grain reproducible.
Rgb applyFilm(Rgb src, FilmProfile p, {double intensity = 1, int seed = 1}) {
  if (intensity <= 0) return src;
  final w = src.w, h = src.h;
  final maxSide = math.max(w, h).toDouble();

  var base = src;
  if (p.softness > 0) {
    final r = math.max(1, (maxSide / 1000 * p.softness * 1.5).round());
    final blurred = _boxBlurRgb(src, r);
    final mix = math.min(1.0, p.softness);
    base = Rgb(w, h, Uint8List(w * h * 3));
    for (var i = 0; i < base.data.length; i++) {
      base.data[i] = (src.data[i] + (blurred.data[i] - src.data[i]) * mix)
          .round();
    }
  }

  final lutR = buildCurveLut(p.curveR),
      lutG = buildCurveLut(p.curveG),
      lutB = buildCurveLut(p.curveB);
  final bloom = p.bloom > 0 ? _makeBloom(base, p) : null;
  final m = p.matrix;
  final identityMatrix =
      m[0] == 1 &&
      m[1] == 0 &&
      m[2] == 0 &&
      m[3] == 0 &&
      m[4] == 1 &&
      m[5] == 0 &&
      m[6] == 0 &&
      m[7] == 0 &&
      m[8] == 1;
  final cell = math.max(1, (p.grainSize * maxSide).round());
  final fadeR = p.fadeColor[0] * 255,
      fadeG = p.fadeColor[1] * 255,
      fadeB = p.fadeColor[2] * 255;

  final out = Rgb(w, h);
  final sd = src.data, bd = base.data, od = out.data;
  for (var y = 0; y < h; y++) {
    final ny = (y - h / 2) / (h / 2);
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 3;
      var r = lutR[bd[i]], g = lutG[bd[i + 1]], b = lutB[bd[i + 2]];

      if (!identityMatrix) {
        final nr = m[0] * r + m[1] * g + m[2] * b;
        final ng = m[3] * r + m[4] * g + m[5] * b;
        final nb = m[6] * r + m[7] * g + m[8] * b;
        r = nr;
        g = ng;
        b = nb;
      }

      var l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      if (p.mono) {
        r = l * p.monoTint[0];
        g = l * p.monoTint[1];
        b = l * p.monoTint[2];
      } else if (p.saturation != 1) {
        r = l + (r - l) * p.saturation;
        g = l + (g - l) * p.saturation;
        b = l + (b - l) * p.saturation;
      }

      if (p.fade > 0) {
        final inv = 1 - (l / 255).clamp(0.0, 1.0);
        final k = p.fade * inv * inv;
        r += (fadeR - r) * k;
        g += (fadeG - g) * k;
        b += (fadeB - b) * k;
      }

      if (bloom != null) {
        final bv = bloom.sample((x + 0.5) / w, (y + 0.5) / h) * p.bloom;
        r = 255 - (255 - r) * (1 - bv * p.bloomTint[0]);
        g = 255 - (255 - g) * (1 - bv * p.bloomTint[1]);
        b = 255 - (255 - b) * (1 - bv * p.bloomTint[2]);
      }

      for (final lk in p.leaks) {
        final dx = (x - lk.x * w) / maxSide, dy = (y - lk.y * h) / maxSide;
        final t = 1 - math.sqrt(dx * dx + dy * dy) / lk.radius;
        if (t > 0) {
          final a = t * t * lk.strength;
          r = 255 - (255 - r) * (1 - a * lk.color[0]);
          g = 255 - (255 - g) * (1 - a * lk.color[1]);
          b = 255 - (255 - b) * (1 - a * lk.color[2]);
        }
      }

      if (p.vignette > 0) {
        final nx = (x - w / 2) / (w / 2);
        final f =
            1 - p.vignette * _smoothstep(0.2, 1.0, (nx * nx + ny * ny) / 2);
        r *= f;
        g *= f;
        b *= f;
      }

      if (p.grain > 0) {
        l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        final amp = p.grain * 34 * (1 - (2 * (l / 255) - 1).abs() * 0.7);
        final nz = _grainNoise(x, y, cell, seed) * amp;
        r += nz;
        g += nz;
        b += nz;
      }

      r = r < 0 ? 0 : (r > 255 ? 255 : r);
      g = g < 0 ? 0 : (g > 255 ? 255 : g);
      b = b < 0 ? 0 : (b > 255 ? 255 : b);
      od[i] = (sd[i] + (r - sd[i]) * intensity + 0.5).toInt();
      od[i + 1] = (sd[i + 1] + (g - sd[i + 1]) * intensity + 0.5).toInt();
      od[i + 2] = (sd[i + 2] + (b - sd[i + 2]) * intensity + 0.5).toInt();
    }
  }
  return out;
}
