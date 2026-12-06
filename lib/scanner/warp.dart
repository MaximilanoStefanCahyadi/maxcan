import 'dart:math' as math;

import 'raster.dart';

/// Solves the homography H (8 params, h8 = 1) that maps each point in [from]
/// to the matching point in [to]. Both are 4 points as 8 doubles (x0,y0,x1,y1,...).
/// Returns null if the system is degenerate.
List<double>? solveHomography(List<double> from, List<double> to) {
  final a = List.generate(8, (_) => List<double>.filled(9, 0));
  for (var i = 0; i < 4; i++) {
    final x = from[i * 2], y = from[i * 2 + 1];
    final u = to[i * 2], v = to[i * 2 + 1];
    a[i * 2] = [x, y, 1, 0, 0, 0, -u * x, -u * y, u];
    a[i * 2 + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y, v];
  }
  for (var col = 0; col < 8; col++) {
    var piv = col;
    for (var r = col + 1; r < 8; r++) {
      if (a[r][col].abs() > a[piv][col].abs()) piv = r;
    }
    if (a[piv][col].abs() < 1e-12) return null;
    final tmp = a[col];
    a[col] = a[piv];
    a[piv] = tmp;
    for (var r = 0; r < 8; r++) {
      if (r == col) continue;
      final f = a[r][col] / a[col][col];
      if (f == 0) continue;
      for (var c = col; c < 9; c++) {
        a[r][c] -= f * a[col][c];
      }
    }
  }
  return List.generate(8, (i) => a[i][8] / a[i][i]);
}

double _dist(List<double> q, int i, int j) => math.sqrt(
  math.pow(q[i * 2] - q[j * 2], 2) + math.pow(q[i * 2 + 1] - q[j * 2 + 1], 2),
);

/// Flattens the quad [q] (pixel coords of [src], order tl,tr,br,bl) into an
/// upright rectangle. Output size follows the longest opposite edges, capped at
/// [maxSide] on the long side.
Rgb warpQuad(Rgb src, List<double> q, {int maxSide = 2200}) {
  var ow = math.max(_dist(q, 0, 1), _dist(q, 3, 2));
  var oh = math.max(_dist(q, 0, 3), _dist(q, 1, 2));
  final k = math.min(1.0, maxSide / math.max(ow, oh));
  ow = math.max(16.0, ow * k);
  oh = math.max(16.0, oh * k);
  final w = ow.round(), h = oh.round();

  final hm = solveHomography([
    0,
    0,
    w - 1.0,
    0,
    w - 1.0,
    h - 1.0,
    0,
    h - 1.0,
  ], q);
  if (hm == null) return resizeBilinear(src, w, h);

  final out = Rgb(w, h);
  final sd = src.data, od = out.data;
  final sw = src.w, sh = src.h;
  final h0 = hm[0],
      h1 = hm[1],
      h2 = hm[2],
      h3 = hm[3],
      h4 = hm[4],
      h5 = hm[5],
      h6 = hm[6],
      h7 = hm[7];

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final den = h6 * x + h7 * y + 1.0;
      var u = (h0 * x + h1 * y + h2) / den;
      var v = (h3 * x + h4 * y + h5) / den;
      u = u < 0 ? 0 : (u > sw - 1.001 ? sw - 1.001 : u);
      v = v < 0 ? 0 : (v > sh - 1.001 ? sh - 1.001 : v);
      final x0 = u.toInt(), y0 = v.toInt();
      final fx = u - x0, fy = v - y0;
      final i00 = (y0 * sw + x0) * 3;
      final i10 = i00 + 3;
      final i01 = i00 + sw * 3;
      final i11 = i01 + 3;
      final o = (y * w + x) * 3;
      for (var c = 0; c < 3; c++) {
        final top = sd[i00 + c] + (sd[i10 + c] - sd[i00 + c]) * fx;
        final bot = sd[i01 + c] + (sd[i11 + c] - sd[i01 + c]) * fx;
        od[o + c] = (top + (bot - top) * fy + 0.5).toInt();
      }
    }
  }
  return out;
}

/// Converts a normalised quad to pixel coordinates of an image of size w x h.
List<double> quadToPixels(List<double> q, int w, int h) => [
  for (var i = 0; i < 4; i++) ...[q[i * 2] * (w - 1), q[i * 2 + 1] * (h - 1)],
];
