// What is blacked out on a page before it may leave the tablet. Pure data.

/// A covered part, in thousandths of the page as the reader gets it.
class CoverBox {
  const CoverBox(this.left, this.top, this.right, this.bottom);

  /// Cut to the page, corners in the right order.
  factory CoverBox.between(double x1, double y1, double x2, double y2) {
    double on(double v) => v.clamp(0, 1000).toDouble();
    return CoverBox(on(x1 < x2 ? x1 : x2), on(y1 < y2 ? y1 : y2), on(x1 < x2 ? x2 : x1), on(y1 < y2 ? y2 : y1));
  }

  final double left, top, right, bottom;
  double get width => right - left;
  double get height => bottom - top;

  bool contains(double x, double y) => x >= left && x <= right && y >= top && y <= bottom;

  List<int> toJson() => [left.floor(), top.floor(), right.ceil(), bottom.ceil()];

  @override
  bool operator ==(Object other) =>
      other is CoverBox && other.left == left && other.top == top && other.right == right && other.bottom == bottom;
  @override
  int get hashCode => Object.hash(left, top, right, bottom);
}

class PageCover {
  const PageCover(this.boxes, {this.nameFound = false, this.checked = false});

  final List<CoverBox> boxes;

  /// The tablet found where the patient's name is written, by itself.
  final bool nameFound;

  /// A person looked at the page and agreed with what is covered.
  final bool checked;

  /// Whether the page may be sent. [alone]: the user lets the tablet decide when it found the name itself.
  bool mayLeave({required bool alone}) => checked || (alone && nameFound);

  PageCover copyWith({List<CoverBox>? boxes, bool? checked}) =>
      PageCover(boxes ?? this.boxes, nameFound: nameFound, checked: checked ?? this.checked);

  Map<String, Object?> toJson() => {
        'boxes': [for (final b in boxes) b.toJson()],
        'name': nameFound,
        'checked': checked,
      };

  /// Null for anything damaged: the page then has to be looked at again.
  static PageCover? fromJson(Map<String, Object?> j) {
    final boxes = j['boxes'];
    if (boxes is! List) return null;
    final out = <CoverBox>[];
    for (final b in boxes) {
      if (b is! List || b.length != 4 || b.any((v) => v is! num)) return null;
      out.add(CoverBox.between((b[0] as num).toDouble(), (b[1] as num).toDouble(), (b[2] as num).toDouble(), (b[3] as num).toDouble()));
    }
    return PageCover(out, nameFound: j['name'] == true, checked: j['checked'] == true);
  }
}
