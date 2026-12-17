// The three looks of a page. Enhanced colour is the reader lab's clean() (reader/images.py): straighten a small
// tilt, even out uneven light, limit the size. Pure Dart: runs in a background isolate.

import 'dart:math' as math;
import 'dart:typed_data';

import '../model/look.dart';
import 'pixels.dart';

class Looks {
  const Looks._();

  /// Long side of the page the reader receives (lab: clean(max_side=2400)).
  static const maxSide = 2400;

  /// Makes the chosen look from the decoded page (RGBA). The result is RGBA, long side at most [maxSide].
  static Pixels render(Pixels rgba, Look look) {
    switch (look) {
      case Look.original:
        return _limit(rgba);
      case Look.enhanced:
        return enhanced(rgba);
      case Look.blackWhite:
        return blackWhite(enhanced(rgba));
    }
  }

  static Pixels _limit(Pixels p) {
    final (w, h) = Px.fit(p.width, p.height, maxSide);
    return Px.shrink(p, w, h);
  }

  /// Lab clean(): deskew, then flatten the light only when the paper is uneven, then limit the size.
  /// (The lab limits last; limiting first gives the same picture much faster on a phone, so it is done first,
  /// with the decisions still taken on the same 1/8-size light map.)
  static Pixels enhanced(Pixels rgba) {
    var out = _limit(rgba);
    final angle = deskewAngle(Px.grey(out));
    if (angle != 0) out = rotate(out, angle);
    return flatten(out).$1;
  }

  // ------------------------------------------------------------------ straightening

  /// Small rotation (within 8 degrees) that makes text rows and grid lines most horizontal. 0 when no angle is
  /// clearly better (a wrong turn hurts more than a slight tilt).
  static double deskewAngle(Pixels grey) {
    final (w, h) = Px.fit(grey.width, grey.height, 800);
    final g = Px.shrink(grey, w, h);
    final bw = adaptiveGaussianInv(g, 25, 15);
    var sum = 0;
    for (final v in bw.data) {
      sum += v;
    }
    if (sum / bw.data.length < 1) return 0; // blank page

    final cx = w / 2, cy = h / 2;
    double score(double a) {
      final rows = Float64List(h);
      final m = _inverse(_rotation(cx, cy, a));
      for (var y = 0; y < h; y++) {
        var s = 0.0;
        for (var x = 0; x < w; x++) {
          final sx = (m[0] * x + m[1] * y + m[2]).round(), sy = (m[3] * x + m[4] * y + m[5]).round();
          if (sx >= 0 && sx < w && sy >= 0 && sy < h) s += bw.data[sy * w + sx];
        }
        rows[y] = s;
      }
      var mean = 0.0;
      for (final r in rows) {
        mean += r;
      }
      mean /= h;
      var v = 0.0;
      for (final r in rows) {
        v += (r - mean) * (r - mean);
      }
      return v / h;
    }

    double bestOf(Iterable<double> angles, Map<double, double> into) {
      double? best;
      for (final a in angles) {
        final s = into[a] = score(a);
        if (best == null || s > into[best]!) best = a;
      }
      return best!;
    }

    final coarse = <double, double>{};
    final b = bestOf([for (var i = -8; i <= 8; i++) i.toDouble()], coarse);
    final fine = <double, double>{};
    final a = bestOf([for (var i = 0; i <= 10; i++) _r2(b - 1 + i * 0.2)], fine);
    final base = score(0);
    if (a.abs() < 0.5 || fine[a]! < base * 1.25) return 0;
    return _r2(a);
  }

  static double _within(double v, double max) => v < 0 ? 0 : (v > max ? max : v);
  static int _index(int v, int length) => v < 0 ? 0 : (v >= length ? length - 1 : v);

  static double _r2(double v) => (v * 100).round() / 100;

  /// cv2.getRotationMatrix2D(centre, angle, 1): [a, b, (1-a)cx - b cy, -b, a, b cx + (1-a) cy].
  static List<double> _rotation(double cx, double cy, double deg) {
    final r = deg * math.pi / 180, a = math.cos(r), b = math.sin(r);
    return [a, b, (1 - a) * cx - b * cy, -b, a, b * cx + (1 - a) * cy];
  }

  static List<double> _inverse(List<double> m) {
    final det = m[0] * m[4] - m[1] * m[3];
    final a = m[4] / det, b = -m[1] / det, d = -m[3] / det, e = m[0] / det;
    return [a, b, -(a * m[2] + b * m[5]), d, e, -(d * m[2] + e * m[5])];
  }

  /// Rotates about the centre, same size, edges repeated (warpAffine, INTER_LINEAR, BORDER_REPLICATE).
  static Pixels rotate(Pixels src, double deg) {
    final w = src.width, h = src.height, c = src.channels;
    final m = _inverse(_rotation(w / 2, h / 2, deg));
    final out = Pixels.blank(w, h, c);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final sx = _within(m[0] * x + m[1] * y + m[2], w - 1.0), sy = _within(m[3] * x + m[4] * y + m[5], h - 1.0);
        final x0 = sx.floor(), y0 = sy.floor();
        final x1 = math.min(x0 + 1, w - 1), y1 = math.min(y0 + 1, h - 1);
        final tx = sx - x0, ty = sy - y0;
        final o = (y * w + x) * c;
        for (var k = 0; k < c; k++) {
          final p = src.data[(y0 * w + x0) * c + k], q = src.data[(y0 * w + x1) * c + k];
          final r = src.data[(y1 * w + x0) * c + k], s = src.data[(y1 * w + x1) * c + k];
          final top = p + (q - p) * tx, bottom = r + (s - r) * tx;
          out.data[o + k] = Px.u8(top + (bottom - top) * ty);
        }
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ light

  /// Evens out uneven lighting (shadow of a hand or phone) when the paper is uneven (unevenness > 0.08).
  /// Returns the page and the unevenness. Colour is kept.
  static (Pixels, double) flatten(Pixels rgba) {
    final w = rgba.width, h = rgba.height;
    final sw = math.max(1, w ~/ 8), sh = math.max(1, h ~/ 8);
    final small = Px.shrink(Px.grey(rgba), sw, sh);
    final k = math.max(3, (math.max(sw, sh) ~/ 10) | 1);
    final bg = median(close5(small), k);
    final (mean, std) = Px.meanStd(bg);
    final unevenness = std / math.max(1.0, mean);
    if (unevenness <= 0.08) return (rgba, unevenness);

    final light = Px.bilinear(median(Px.shrink(rgba, sw, sh), k), w, h);
    final out = Pixels.blank(w, h, rgba.channels);
    final s = rgba.data, l = light.data, d = out.data, c = rgba.channels;
    for (var i = 0; i < d.length; i += c) {
      for (var j = 0; j < 3; j++) {
        final b = l[i + j];
        d[i + j] = b == 0 ? 0 : Px.u8(s[i + j] * 245 / b);
      }
      if (c == 4) d[i + 3] = 255;
    }
    return (out, unevenness);
  }

  /// Morphological close with a 5 x 5 square (dilate, then erode); grey only.
  static Pixels close5(Pixels g) => _morph(_morph(g, true), false);

  static Pixels _morph(Pixels g, bool dilate) {
    final w = g.width, h = g.height;
    Pixels pass(Pixels src, bool horizontal) {
      final out = Pixels.blank(w, h, 1);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          var v = dilate ? 0 : 255;
          for (var t = -2; t <= 2; t++) {
            final xx = horizontal ? x + t : x, yy = horizontal ? y : y + t;
            if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
            final p = src.data[yy * w + xx];
            v = dilate ? math.max(v, p) : math.min(v, p);
          }
          out.data[y * w + x] = v;
        }
      }
      return out;
    }

    return pass(pass(g, true), false);
  }

  /// Median filter, square [k] x [k] window, edges repeated (cv2.medianBlur). Sliding histogram, any channels.
  static Pixels median(Pixels src, int k) {
    final w = src.width, h = src.height, c = src.channels, r = k ~/ 2;
    final out = Pixels.blank(w, h, c);
    final half = (k * k) ~/ 2;
    final hist = Int32List(256);
    int clampX(int x) => x < 0 ? 0 : (x >= w ? w - 1 : x);
    int clampY(int y) => y < 0 ? 0 : (y >= h ? h - 1 : y);
    for (var ch = 0; ch < c; ch++) {
      if (c == 4 && ch == 3) {
        for (var i = 3; i < out.data.length; i += 4) {
          out.data[i] = 255;
        }
        continue;
      }
      for (var y = 0; y < h; y++) {
        hist.fillRange(0, 256, 0);
        for (var dy = -r; dy <= r; dy++) {
          for (var dx = -r; dx <= r; dx++) {
            hist[src.data[(clampY(y + dy) * w + clampX(dx)) * c + ch]]++;
          }
        }
        for (var x = 0; x < w; x++) {
          if (x > 0) {
            for (var dy = -r; dy <= r; dy++) {
              final row = clampY(y + dy) * w;
              hist[src.data[(row + clampX(x - r - 1)) * c + ch]]--;
              hist[src.data[(row + clampX(x + r)) * c + ch]]++;
            }
          }
          var seen = 0, v = 0;
          while (true) {
            seen += hist[v];
            if (seen > half) break;
            v++;
          }
          out.data[(y * w + x) * c + ch] = v;
        }
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ thresholds

  /// cv2.adaptiveThreshold(g, 255, ADAPTIVE_THRESH_GAUSSIAN_C, THRESH_BINARY_INV, block, c): ink = 255.
  static Pixels adaptiveGaussianInv(Pixels g, int block, double c) {
    final blurred = _gaussian(g, block);
    final out = Pixels.blank(g.width, g.height, 1);
    for (var i = 0; i < g.data.length; i++) {
      out.data[i] = g.data[i] > blurred[i] - c ? 0 : 255;
    }
    return out;
  }

  /// Separable Gaussian blur with OpenCV's default sigma for the size, edges repeated. Returns float values.
  static Float64List _gaussian(Pixels g, int size) {
    final sigma = 0.3 * ((size - 1) * 0.5 - 1) + 0.8, r = size ~/ 2;
    final kernel = Float64List(size);
    var total = 0.0;
    for (var i = 0; i < size; i++) {
      final x = i - r;
      total += kernel[i] = math.exp(-(x * x) / (2 * sigma * sigma));
    }
    for (var i = 0; i < size; i++) {
      kernel[i] /= total;
    }
    final w = g.width, h = g.height;
    final tmp = Float64List(w * h), out = Float64List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var s = 0.0;
        for (var i = 0; i < size; i++) {
          final xx = _index(x + i - r, w);
          s += g.data[y * w + xx] * kernel[i];
        }
        tmp[y * w + x] = s;
      }
    }
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var s = 0.0;
        for (var i = 0; i < size; i++) {
          final yy = _index(y + i - r, h);
          s += tmp[yy * w + x] * kernel[i];
        }
        out[y * w + x] = s;
      }
    }
    return out;
  }

  /// Black & white: local-mean threshold on the even-lit grey page (31 px window, 10 below the mean = ink).
  static Pixels blackWhite(Pixels rgba) {
    final g = Px.grey(rgba);
    final w = g.width, h = g.height, r = 15;
    final integral = Float64List((w + 1) * (h + 1));
    for (var y = 0; y < h; y++) {
      var row = 0.0;
      for (var x = 0; x < w; x++) {
        row += g.data[y * w + x];
        integral[(y + 1) * (w + 1) + x + 1] = integral[y * (w + 1) + x + 1] + row;
      }
    }
    final out = Pixels.blank(w, h, 4);
    for (var y = 0; y < h; y++) {
      final y0 = math.max(0, y - r), y1 = math.min(h, y + r + 1);
      for (var x = 0; x < w; x++) {
        final x0 = math.max(0, x - r), x1 = math.min(w, x + r + 1);
        final area = (x1 - x0) * (y1 - y0);
        final sum = integral[y1 * (w + 1) + x1] - integral[y0 * (w + 1) + x1] - integral[y1 * (w + 1) + x0] +
            integral[y0 * (w + 1) + x0];
        final v = g.data[y * w + x] < sum / area - 10 ? 0 : 255;
        final o = (y * w + x) * 4;
        out.data[o] = v;
        out.data[o + 1] = v;
        out.data[o + 2] = v;
        out.data[o + 3] = 255;
      }
    }
    return out;
  }
}
