// Small image maths on raw pixel buffers. Pure Dart (no Flutter), so it runs in a background isolate and is
// unit-tested against the reader lab's OpenCV numbers (test/capture/fixtures/lab_measures.json).
//
// Where OpenCV has a convention (grey formula, border handling, rounding) it is copied, so the tablet and the
// lab reach the same numbers on the same picture.

import 'dart:math' as math;
import 'dart:typed_data';

/// Pixels in rows, [channels] bytes per pixel (1 = grey, 4 = RGBA).
class Pixels {
  Pixels(this.width, this.height, this.channels, this.data) {
    if (data.length != width * height * channels) throw ArgumentError('Pixel buffer has the wrong size.');
  }

  Pixels.blank(this.width, this.height, this.channels) : data = Uint8List(width * height * channels);

  final int width, height, channels;
  final Uint8List data;

  int get length => width * height;
  int get longSide => math.max(width, height);
}

class Px {
  const Px._();

  /// Rounds and saturates to a byte, like OpenCV `saturate_cast<uchar>`.
  static int u8(double v) {
    final r = v.round();
    return r < 0 ? 0 : (r > 255 ? 255 : r);
  }

  /// OpenCV's RGB to grey (fixed point, same rounding as cv::cvtColor).
  static Pixels grey(Pixels rgba) {
    if (rgba.channels == 1) return rgba;
    final out = Pixels.blank(rgba.width, rgba.height, 1);
    final s = rgba.data, d = out.data, c = rgba.channels;
    for (var i = 0, j = 0; j < d.length; i += c, j++) {
      d[j] = (s[i] * 4899 + s[i + 1] * 9617 + s[i + 2] * 1868 + 8192) >> 14;
    }
    return out;
  }

  /// Size that makes the long side at most [maxSide] (OpenCV-style int truncation, like the lab).
  static (int, int) fit(int w, int h, int maxSide) {
    final long = math.max(w, h);
    if (long <= maxSide) return (w, h);
    final scale = maxSide / long;
    return (math.max(1, (w * scale).toInt()), math.max(1, (h * scale).toInt()));
  }

  /// Shrinks by averaging the source area under each output pixel (like INTER_AREA, with fractional edges).
  static Pixels shrink(Pixels src, int nw, int nh) {
    if (nw == src.width && nh == src.height) return src;
    final c = src.channels, sw = src.width, sh = src.height;
    final sx = sw / nw, sy = sh / nh;
    final out = Pixels.blank(nw, nh, c);
    final acc = Float64List(c);
    for (var y = 0; y < nh; y++) {
      final y0 = y * sy, y1 = math.min(sh.toDouble(), y0 + sy);
      for (var x = 0; x < nw; x++) {
        final x0 = x * sx, x1 = math.min(sw.toDouble(), x0 + sx);
        acc.fillRange(0, c, 0);
        var area = 0.0;
        for (var yy = y0.floor(); yy < y1; yy++) {
          final wy = math.min(yy + 1.0, y1) - math.max(yy.toDouble(), y0);
          if (wy <= 0) continue;
          for (var xx = x0.floor(); xx < x1; xx++) {
            final wx = math.min(xx + 1.0, x1) - math.max(xx.toDouble(), x0);
            if (wx <= 0) continue;
            final wgt = wx * wy, o = (yy * sw + xx) * c;
            for (var k = 0; k < c; k++) {
              acc[k] += src.data[o + k] * wgt;
            }
            area += wgt;
          }
        }
        final o = (y * nw + x) * c;
        for (var k = 0; k < c; k++) {
          out.data[o + k] = u8(acc[k] / area);
        }
      }
    }
    return out;
  }

  /// Bilinear resize (enlarging the light map back to page size), like INTER_LINEAR.
  static Pixels bilinear(Pixels src, int nw, int nh) {
    final c = src.channels, sw = src.width, sh = src.height;
    final out = Pixels.blank(nw, nh, c);
    final fx = sw / nw, fy = sh / nh;
    for (var y = 0; y < nh; y++) {
      var sy = (y + 0.5) * fy - 0.5;
      if (sy < 0) sy = 0;
      final y0 = math.min(sy.floor(), sh - 1), y1 = math.min(y0 + 1, sh - 1);
      final ty = sy - y0;
      for (var x = 0; x < nw; x++) {
        var sx = (x + 0.5) * fx - 0.5;
        if (sx < 0) sx = 0;
        final x0 = math.min(sx.floor(), sw - 1), x1 = math.min(x0 + 1, sw - 1);
        final tx = sx - x0;
        final o = (y * nw + x) * c;
        for (var k = 0; k < c; k++) {
          final a = src.data[(y0 * sw + x0) * c + k], b = src.data[(y0 * sw + x1) * c + k];
          final p = src.data[(y1 * sw + x0) * c + k], q = src.data[(y1 * sw + x1) * c + k];
          final top = a + (b - a) * tx, bottom = p + (q - p) * tx;
          out.data[o + k] = u8(top + (bottom - top) * ty);
        }
      }
    }
    return out;
  }

  /// Turns the picture clockwise by [quarterTurns] x 90 degrees.
  static Pixels turn(Pixels p, int quarterTurns) {
    final q = quarterTurns % 4;
    if (q == 0) return p;
    final w = p.width, h = p.height, c = p.channels;
    final nw = q == 2 ? w : h, nh = q == 2 ? h : w;
    final out = Pixels.blank(nw, nh, c);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final int nx, ny;
        switch (q) {
          case 1:
            nx = h - 1 - y;
            ny = x;
          case 2:
            nx = w - 1 - x;
            ny = h - 1 - y;
          default:
            nx = y;
            ny = w - 1 - x;
        }
        final s = (y * w + x) * c, d = (ny * nw + nx) * c;
        for (var k = 0; k < c; k++) {
          out.data[d + k] = p.data[s + k];
        }
      }
    }
    return out;
  }

  /// Variance of the Laplacian (3x3, [0 1 0; 1 -4 1; 0 1 0], border reflect-101), as cv2.Laplacian(..).var().
  static double laplacianVariance(Pixels g) {
    final w = g.width, h = g.height, d = g.data;
    if (w < 2 || h < 2) return 0;
    int at(int x, int y) {
      if (x < 0) x = -x;
      if (y < 0) y = -y;
      if (x >= w) x = 2 * w - 2 - x;
      if (y >= h) y = 2 * h - 2 - y;
      return d[y * w + x];
    }

    var sum = 0.0, sumSq = 0.0;
    for (var y = 0; y < h; y++) {
      final inner = y > 0 && y < h - 1;
      for (var x = 0; x < w; x++) {
        final int v;
        if (inner && x > 0 && x < w - 1) {
          final i = y * w + x;
          v = d[i - w] + d[i + w] + d[i - 1] + d[i + 1] - 4 * d[i];
        } else {
          v = at(x, y - 1) + at(x, y + 1) + at(x - 1, y) + at(x + 1, y) - 4 * at(x, y);
        }
        sum += v;
        sumSq += v * v;
      }
    }
    final n = (w * h).toDouble(), mean = sum / n;
    return sumSq / n - mean * mean;
  }

  /// Mean and population standard deviation of a grey image.
  static (double, double) meanStd(Pixels g) {
    var sum = 0.0, sumSq = 0.0;
    for (final v in g.data) {
      sum += v;
      sumSq += v * v;
    }
    final n = g.data.length.toDouble(), mean = sum / n;
    return (mean, math.sqrt(math.max(0, sumSq / n - mean * mean)));
  }

  /// numpy.percentile (linear interpolation) of a grey image, from its histogram.
  static double percentile(Pixels g, double p) {
    final hist = Int64List(256);
    for (final v in g.data) {
      hist[v]++;
    }
    final pos = p / 100 * (g.data.length - 1);
    final lo = pos.floor(), hi = pos.ceil();
    int valueAt(int rank) {
      var seen = 0;
      for (var v = 0; v < 256; v++) {
        seen += hist[v];
        if (seen > rank) return v;
      }
      return 255;
    }

    final a = valueAt(lo), b = valueAt(hi);
    return a + (b - a) * (pos - lo);
  }

  /// Share of the page covered by blown-out patches big enough to hide writing (lab's glare rule):
  /// measured only when the paper is greyer than 235, counting 8-connected regions of >= 250 larger than 0.2 %.
  static double glare(Pixels g) {
    if (percentile(g, 75) >= 235) return 0;
    final w = g.width, h = g.height, d = g.data, n = w * h;
    final seen = Uint8List(n);
    final minArea = n * 0.002;
    final stack = Int32List(n);
    var big = 0;
    for (var start = 0; start < n; start++) {
      if (d[start] < 250 || seen[start] == 1) continue;
      var top = 0, area = 0;
      stack[top++] = start;
      seen[start] = 1;
      while (top > 0) {
        final i = stack[--top];
        area++;
        final x = i % w, y = i ~/ w;
        for (var dy = -1; dy <= 1; dy++) {
          final yy = y + dy;
          if (yy < 0 || yy >= h) continue;
          for (var dx = -1; dx <= 1; dx++) {
            final xx = x + dx;
            if (xx < 0 || xx >= w || (dx == 0 && dy == 0)) continue;
            final j = yy * w + xx;
            if (seen[j] == 0 && d[j] >= 250) {
              seen[j] = 1;
              stack[top++] = j;
            }
          }
        }
      }
      if (area > minArea) big += area;
    }
    return big / n;
  }

  /// 256-bit difference hash (16 x 16 comparisons on a 17 x 16 grey copy), as 64 hex characters.
  /// Two photos of the same page give hashes a few bits apart.
  static String dhash(Pixels g) {
    final s = shrink(g, 17, 16).data;
    final sb = StringBuffer();
    var nibble = 0, bits = 0;
    for (var y = 0; y < 16; y++) {
      for (var x = 0; x < 16; x++) {
        nibble = (nibble << 1) | (s[y * 17 + x] > s[y * 17 + x + 1] ? 1 : 0);
        if (++bits == 4) {
          sb.write(nibble.toRadixString(16));
          nibble = 0;
          bits = 0;
        }
      }
    }
    return sb.toString();
  }

  /// Number of differing bits between two hashes of the same length; -1 when they cannot be compared.
  static int hamming(String a, String b) {
    if (a.length != b.length) return -1;
    var n = 0;
    for (var i = 0; i < a.length; i++) {
      var x = int.parse(a[i], radix: 16) ^ int.parse(b[i], radix: 16);
      while (x != 0) {
        n += x & 1;
        x >>= 1;
      }
    }
    return n;
  }
}
