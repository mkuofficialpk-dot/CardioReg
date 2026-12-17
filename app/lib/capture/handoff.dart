// What the capture module hands to the app's Import review when every section is read and checked:
// one ImportResult for all sections together, where each value was found, and which values the doctor already
// confirmed in a section (they keep a green tick; the rest stay amber "to check" in the record).

import '../data/import_parser.dart';

class CaptureHandoff {
  const CaptureHandoff({
    required this.result,
    required this.sources,
    required this.confirmed,
    required this.intro,
    required this.photos,
  });

  /// All sections' values, exactly in the app's import format ('_icu' rows keep their checked flags).
  final ImportResult result;

  /// Where each value was found ("Lab reports, photo 5: “Creat 1.4 mg/dl”").
  final Map<String, String> sources;

  /// Field keys confirmed in a section.
  final Set<String> confirmed;

  /// One or two lines for the top of the review.
  final String intro;

  /// Photos that will be deleted once the values are added (unless the doctor keeps them).
  final int photos;
}

/// Shows the app's Import review for [handoff] and returns true when the values were added to the record.
/// Implemented by the app (the record screen), so the module never touches records itself.
typedef CaptureReview = Future<bool> Function(CaptureHandoff handoff);
