// The quality check of one page, the same way the reader lab does it (reader/images.py: measure + quality).
// Pure Dart: runs in a background isolate.

import '../model/quality.dart';
import 'pixels.dart';

class PageMeasure {
  const PageMeasure(this.report, this.hash);
  final QualityReport report;

  /// Difference hash for the repeat check.
  final String hash;
}

class Measure {
  const Measure._();

  /// Measured on a copy whose long side is at most 1500 px, so numbers compare across cameras (lab rule).
  static const measureSide = 1500;

  /// [rgba] is the decoded page (any size); [originalLongSide] is the long side of the photo as taken.
  static PageMeasure page(Pixels rgba, {required int originalLongSide, QualityThresholds t = QualityThresholds.lab}) {
    final (w, h) = Px.fit(rgba.width, rgba.height, measureSide);
    final grey = Px.grey(Px.shrink(rgba, w, h));
    final (bright, contrast) = Px.meanStd(grey);
    final report = QualityReport.judge(
      sharpness: Px.laplacianVariance(grey),
      brightness: bright,
      contrast: contrast,
      glare: Px.glare(grey),
      longSidePx: originalLongSide,
      t: t,
    );
    return PageMeasure(report, Px.dhash(grey));
  }

  /// Two pages closer than this (out of 256 bits) are treated as the same page photographed twice.
  static const repeatBits = 10;

  static bool isRepeat(String a, String b) {
    final d = Px.hamming(a, b);
    return d >= 0 && d <= repeatBits;
  }
}
