// The words the tablet's own text recognition found on a page, and where. Pure data.

/// Places are in thousandths of the page, so they fit any size of the same picture.
class PageWord {
  const PageWord(this.text, {required this.left, required this.top, required this.right, required this.bottom});
  final String text;
  final double left, top, right, bottom;

  double get height => bottom - top;
  double get middle => (top + bottom) / 2;
}

class PageText {
  const PageText(this.words);
  final List<PageWord> words;

  /// Latin letters found: high on printed pages, low on handwritten ones.
  int get letters => words.fold(0, (n, w) => n + RegExp('[A-Za-z]').allMatches(w.text).length);

  /// Words side by side on the page, left to right, whatever order they were found in.
  List<List<PageWord>> get rows {
    final out = <List<PageWord>>[];
    for (final w in [...words]..sort((a, b) => a.middle.compareTo(b.middle))) {
      final row = out.lastOrNull;
      // Compared with the word just above, not the first one, so a slightly tilted line stays one row.
      if (row != null && w.middle - row.last.middle < 0.45 * (w.height < row.last.height ? w.height : row.last.height)) {
        row.add(w);
      } else {
        out.add([w]);
      }
    }
    for (final r in out) {
      r.sort((a, b) => a.left.compareTo(b.left));
    }
    return out;
  }
}
