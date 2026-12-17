// Result of the on-tablet quality check of one page.
//
// The thresholds match the reader lab (catalog/rules.json "quality"), so the tablet and the reader judge a photo
// the same way. A warning never blocks: the user always decides.

/// What the check found. Several can apply to one page.
enum QualityIssue {
  blurry('blurry', 'Blurry', 'The lower rows may not be readable. Retake it while the page is in front of you.'),
  dark('dark', 'Dark', 'Turn on the flash or move nearer the light.'),
  glare('glare', 'Glare', 'Light covers part of the text. Tilt the page away from the lamp.'),
  lowContrast('low_contrast', 'Faint', 'The writing is faint. Try Enhanced colour or more light.'),
  small('small', 'Small', 'The photo is small; small text may be unreadable.'),
  repeat('repeat', 'Repeat', 'This page looks the same as another page in this section.'),
  unchecked('unchecked', 'Not checked', 'This page could not be checked. You can still read it.');

  const QualityIssue(this.id, this.word, this.advice);
  final String id;

  /// One word for the status under a thumbnail.
  final String word;

  /// One sentence for the banner.
  final String advice;

  static QualityIssue? fromId(String id) {
    for (final q in values) {
      if (q.id == id) return q;
    }
    return null;
  }
}

/// Thresholds. Defaults are the reader lab's values; kept in one place so they can be tuned without code changes
/// elsewhere.
class QualityThresholds {
  const QualityThresholds({
    this.minLongSidePx = 1000,
    this.blurReject = 25,
    this.blurWarn = 60,
    this.darkReject = 60,
    this.darkWarn = 90,
    this.glareWarnFraction = 0.02,
    this.contrastWarn = 25,
  });

  final int minLongSidePx;
  final double blurReject, blurWarn, darkReject, darkWarn, glareWarnFraction, contrastWarn;

  static const lab = QualityThresholds();
}

/// Measurements of one page plus what they mean.
class QualityReport {
  const QualityReport({
    required this.sharpness,
    required this.brightness,
    required this.contrast,
    required this.glare,
    required this.longSidePx,
    this.issues = const {},
    this.retakeSuggested = false,
  });

  /// Not measured yet (the check runs in the background).
  static const pending = QualityReport(sharpness: -1, brightness: -1, contrast: -1, glare: 0, longSidePx: 0);

  final double sharpness; // variance of the Laplacian on a grey copy
  final double brightness; // mean grey level, 0-255
  final double contrast; // standard deviation of grey
  final double glare; // fraction of blown-out pixels on grey paper
  final int longSidePx;
  final Set<QualityIssue> issues;

  /// True when an issue is bad enough that a retake is the main suggestion (below the lab's reject level).
  final bool retakeSuggested;

  bool get isPending => sharpness < 0;
  bool get isSharp => !isPending && issues.isEmpty;

  /// Decide the issues from the measurements, with the lab's rules.
  static QualityReport judge({
    required double sharpness,
    required double brightness,
    required double contrast,
    required double glare,
    required int longSidePx,
    QualityThresholds t = QualityThresholds.lab,
  }) {
    final issues = <QualityIssue>{};
    var retake = false;
    if (sharpness < t.blurReject) {
      issues.add(QualityIssue.blurry);
      retake = true;
    } else if (sharpness < t.blurWarn) {
      issues.add(QualityIssue.blurry);
    }
    if (brightness < t.darkReject) {
      issues.add(QualityIssue.dark);
      retake = true;
    } else if (brightness < t.darkWarn) {
      issues.add(QualityIssue.dark);
    }
    if (glare > t.glareWarnFraction) issues.add(QualityIssue.glare);
    if (contrast < t.contrastWarn) issues.add(QualityIssue.lowContrast);
    if (longSidePx > 0 && longSidePx < t.minLongSidePx) {
      issues.add(QualityIssue.small);
      retake = true;
    }
    return QualityReport(
      sharpness: sharpness,
      brightness: brightness,
      contrast: contrast,
      glare: glare,
      longSidePx: longSidePx,
      issues: issues,
      retakeSuggested: retake,
    );
  }

  /// The check itself failed (for example a damaged photo).
  static const failed = QualityReport(
      sharpness: 0, brightness: 0, contrast: 0, glare: 0, longSidePx: 0, issues: {QualityIssue.unchecked});

  QualityReport withRepeat() => QualityReport(
        sharpness: sharpness,
        brightness: brightness,
        contrast: contrast,
        glare: glare,
        longSidePx: longSidePx,
        issues: {...issues, QualityIssue.repeat},
        retakeSuggested: retakeSuggested,
      );

  Map<String, Object?> toJson() => {
        'sharpness': sharpness,
        'brightness': brightness,
        'contrast': contrast,
        'glare': glare,
        'long_side': longSidePx,
        'issues': [for (final i in issues) i.id],
        'retake': retakeSuggested,
      };

  static QualityReport fromJson(Map<String, Object?>? j) {
    if (j == null) return pending;
    double n(String k, double d) => (j[k] as num?)?.toDouble() ?? d;
    return QualityReport(
      sharpness: n('sharpness', -1),
      brightness: n('brightness', -1),
      contrast: n('contrast', -1),
      glare: n('glare', 0),
      longSidePx: (j['long_side'] as num?)?.toInt() ?? 0,
      issues: {
        for (final id in (j['issues'] as List? ?? const []))
          if (QualityIssue.fromId(id.toString()) case final q?) q,
      },
      retakeSuggested: j['retake'] == true,
    );
  }
}
