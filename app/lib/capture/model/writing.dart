// How a page is written. It decides which reading model a page goes to, not which section it belongs to.

enum Writing {
  printed('printed'),

  /// Written by hand, or a printed form filled in by hand.
  handwritten('handwritten');

  const Writing(this.id);
  final String id;

  Writing get other => this == printed ? handwritten : printed;

  /// Null for a missing or unknown id: the page then follows what was measured.
  static Writing? fromId(String? id) {
    for (final w in values) {
      if (w.id == id) return w;
    }
    return null;
  }
}
