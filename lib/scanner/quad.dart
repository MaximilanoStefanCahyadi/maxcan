import 'dart:math' as math;
import 'dart:typed_data';

import 'raster.dart';

/// A quad is 8 doubles: tl.x, tl.y, tr.x, tr.y, br.x, br.y, bl.x, bl.y.
/// Detection returns coordinates normalised to 0..1.

List<double> insetQuad([double m = 0.08]) => [
  m,
  m,
  1 - m,
  m,
  1 - m,
  1 - m,
  m,
  1 - m,
];

List<double> fullQuad() => [0, 0, 1, 0, 1, 1, 0, 1];

double quadArea(List<double> q) {
  var a = 0.0;
  for (var i = 0; i < 4; i++) {
    final j = (i + 1) % 4;
    a += q[i * 2] * q[j * 2 + 1] - q[j * 2] * q[i * 2 + 1];
  }
  return a.abs() / 2;
}

bool _isConvex(List<double> q) {
  double? sign;
  for (var i = 0; i < 4; i++) {
    final a = i, b = (i + 1) % 4, c = (i + 2) % 4;
    final cross =
        (q[b * 2] - q[a * 2]) * (q[c * 2 + 1] - q[b * 2 + 1]) -
        (q[b * 2 + 1] - q[a * 2 + 1]) * (q[c * 2] - q[b * 2]);
    if (cross.abs() < 1e-9) return false;
    sign ??= cross.sign;
    if (cross.sign != sign) return false;
  }
  return true;
}

Uint8List _boxBlur3(Uint8List s, int w, int h) {
  final o = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var sum = 0, n = 0;
      for (var yy = math.max(0, y - 1); yy <= math.min(h - 1, y + 1); yy++) {
        for (var xx = math.max(0, x - 1); xx <= math.min(w - 1, x + 1); xx++) {
          sum += s[yy * w + xx];
          n++;
        }
      }
      o[y * w + x] = sum ~/ n;
    }
  }
  return o;
}

int _otsu(Uint8List g) {
  final hist = List<int>.filled(256, 0);
  for (final v in g) {
    hist[v]++;
  }
  final total = g.length;
  var sumAll = 0.0;
  for (var i = 0; i < 256; i++) {
    sumAll += i * hist[i];
  }
  var wB = 0, best = 0;
  var sumB = 0.0, maxVar = -1.0;
  for (var t = 0; t < 256; t++) {
    wB += hist[t];
    if (wB == 0) continue;
    final wF = total - wB;
    if (wF == 0) break;
    sumB += t * hist[t];
    final mB = sumB / wB, mF = (sumAll - sumB) / wF;
    final v = wB.toDouble() * wF * (mB - mF) * (mB - mF);
    if (v > maxVar) {
      maxVar = v;
      best = t;
    }
  }
  return best;
}

Uint8List _morph(Uint8List m, int w, int h, {required bool erode}) {
  final o = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var v = erode ? 1 : 0;
      for (var dy = -1; dy <= 1 && (erode ? v == 1 : v == 0); dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx, yy = y + dy;
          // out of bounds counts as "set" for erode so blobs touching the frame keep their edge
          final n = (xx < 0 || yy < 0 || xx >= w || yy >= h)
              ? (erode ? 1 : 0)
              : m[yy * w + xx];
          if (erode && n == 0) {
            v = 0;
            break;
          }
          if (!erode && n == 1) {
            v = 1;
            break;
          }
        }
      }
      o[y * w + x] = v;
    }
  }
  return o;
}

/// Sets every 0-pixel that is not connected to the frame border to 1. Text and
/// pictures on a page leave holes in its mask; filling them keeps the page a solid
/// blob so its corners and fill ratio come out right.
Uint8List _fillHoles(Uint8List mask, int w, int h) {
  final outside = Uint8List(w * h);
  final stack = Int32List(w * h);
  var sp = 0;
  void seed(int x, int y) {
    final i = y * w + x;
    if (mask[i] == 0 && outside[i] == 0) {
      outside[i] = 1;
      stack[sp++] = i;
    }
  }

  for (var x = 0; x < w; x++) {
    seed(x, 0);
    seed(x, h - 1);
  }
  for (var y = 0; y < h; y++) {
    seed(0, y);
    seed(w - 1, y);
  }
  while (sp > 0) {
    final i = stack[--sp];
    final x = i % w, y = i ~/ w;
    if (x > 0) seed(x - 1, y);
    if (x < w - 1) seed(x + 1, y);
    if (y > 0) seed(x, y - 1);
    if (y < h - 1) seed(x, y + 1);
  }
  final o = Uint8List(w * h);
  for (var i = 0; i < o.length; i++) {
    o[i] = (mask[i] == 1 || outside[i] == 0) ? 1 : 0;
  }
  return o;
}

class _Blob {
  int count = 0;
  int minSum = 1 << 30,
      maxSum = -(1 << 30),
      minDiff = 1 << 30,
      maxDiff = -(1 << 30);
  // pixel coords of extremes: tl (min x+y), br (max x+y), tr (max x-y), bl (min x-y)
  int tlx = 0, tly = 0, brx = 0, bry = 0, trx = 0, tryy = 0, blx = 0, bly = 0;
}

_Blob? _largestBlob(Uint8List mask, int w, int h) {
  final seen = Uint8List(w * h);
  final stack = Int32List(w * h);
  _Blob? best;
  for (var seed = 0; seed < w * h; seed++) {
    if (mask[seed] == 0 || seen[seed] == 1) continue;
    final b = _Blob();
    var sp = 0;
    stack[sp++] = seed;
    seen[seed] = 1;
    while (sp > 0) {
      final i = stack[--sp];
      final x = i % w, y = i ~/ w;
      b.count++;
      final s = x + y, d = x - y;
      if (s < b.minSum) {
        b.minSum = s;
        b.tlx = x;
        b.tly = y;
      }
      if (s > b.maxSum) {
        b.maxSum = s;
        b.brx = x;
        b.bry = y;
      }
      if (d > b.maxDiff) {
        b.maxDiff = d;
        b.trx = x;
        b.tryy = y;
      }
      if (d < b.minDiff) {
        b.minDiff = d;
        b.blx = x;
        b.bly = y;
      }
      void push(int nx, int ny) {
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) return;
        final ni = ny * w + nx;
        if (mask[ni] == 1 && seen[ni] == 0) {
          seen[ni] = 1;
          stack[sp++] = ni;
        }
      }

      push(x + 1, y);
      push(x - 1, y);
      push(x, y + 1);
      push(x, y - 1);
    }
    if (best == null || b.count > best.count) best = b;
  }
  return best;
}

/// Finds the page/card as the biggest blob that is clearly brighter OR darker
/// than its surroundings and returns its 4 corners (normalised, tl,tr,br,bl),
/// or null when nothing page-shaped is found.
///
/// Works on a small luma grid (~160-360 px wide) so it is cheap enough to run on
/// live camera frames. Limitation: needs reasonable contrast between page and
/// background. For white paper on a white desk it returns null and the UI falls
/// back to a manual crop.
List<double>? detectQuad(GrayImg g) {
  final w = g.w, h = g.h;
  if (w < 16 || h < 16) return null;
  final blurred = _boxBlur3(g.data, w, h);
  final t = _otsu(blurred);

  List<double>? best;
  var bestScore = 0.0;
  for (final bright in [true, false]) {
    var mask = Uint8List(w * h);
    for (var i = 0; i < mask.length; i++) {
      mask[i] = (bright ? blurred[i] > t : blurred[i] <= t) ? 1 : 0;
    }
    mask = _morph(_morph(mask, w, h, erode: true), w, h, erode: false);
    mask = _fillHoles(mask, w, h);
    final blob = _largestBlob(mask, w, h);
    if (blob == null) continue;

    final q = <double>[
      blob.tlx / w,
      blob.tly / h,
      (blob.trx + 1) / w,
      blob.tryy / h,
      (blob.brx + 1) / w,
      (blob.bry + 1) / h,
      blob.blx / w,
      (blob.bly + 1) / h,
    ];
    final area = quadArea(q);
    if (area < 0.10 || area > 0.97 || !_isConvex(q)) continue;
    final fill = (blob.count / (w * h)) / area;
    if (fill < 0.80) continue;
    final score = fill * math.sqrt(area);
    if (score > bestScore) {
      bestScore = score;
      best = q;
    }
  }
  return best;
}

List<double>? detectQuadRgb(Rgb s) =>
    detectQuad(toGray(resizeToMaxSide(s, 360)));
