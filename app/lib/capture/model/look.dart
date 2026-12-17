/// How a page is shown and what the reader reads. The untouched original is always kept as a backup.
enum Look {
  original('original', 'Original', 'Exactly as photographed'),
  enhanced('enhanced', 'Enhanced colour', 'White paper, no shadow, pen colours kept'),
  blackWhite('bw', 'Black & white', 'Sharpest for typed text; faint pen may fade');

  const Look(this.id, this.title, this.subtitle);

  /// Stable id stored in the database.
  final String id;
  final String title;
  final String subtitle;

  /// Enhanced colour is the default for every section (decision of 17 Dec 2026).
  static const standard = Look.enhanced;

  static Look fromId(String? id) => values.firstWhere((l) => l.id == id, orElse: () => standard);
}
