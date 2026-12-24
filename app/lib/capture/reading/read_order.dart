// Which waiting page a lane reads next. Pure.
//
// Strong lane: ICU sheets, then handwritten pages from every section, then printed pages getting a second try.
// So a printed page never takes the strong model from a handwritten one. Within a group: first asked, first read,
// in page order.

import '../model/read_job.dart';

class ReadOrder {
  const ReadOrder._();

  static ReadJob? next(Iterable<ReadJob> jobs, ReadLane lane) {
    ReadJob? best;
    for (final j in jobs) {
      if (j.state != JobState.waiting || j.tier?.lane != lane) continue;
      if (best == null || _compare(j, best) < 0) best = j;
    }
    return best;
  }

  static int _rank(ReadJob j) => switch (j.route) { 'icu' => 0, 'printed' => 2, _ => 1 };

  static int _compare(ReadJob a, ReadJob b) {
    var c = _rank(a).compareTo(_rank(b));
    if (c == 0) c = a.queuedAt.compareTo(b.queuedAt);
    if (c == 0) c = a.section.index.compareTo(b.section.index);
    return c != 0 ? c : a.position.compareTo(b.position);
  }
}
