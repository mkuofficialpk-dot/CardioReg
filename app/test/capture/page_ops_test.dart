import 'package:cardioreg/capture/model/capture_page.dart';
import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/model/page_ops.dart';
import 'package:cardioreg/capture/model/quality.dart';
import 'package:flutter_test/flutter_test.dart';

CapturePage _p(String id, CaptureSection s, int pos) => CapturePage(
      id: id,
      sessionId: 's1',
      section: s,
      position: pos,
      source: PageSource.scanner,
      look: Look.standard,
      quality: QualityReport.pending,
      state: PageState.added,
      createdAt: DateTime.utc(2026, 12, 17),
    );

/// Applies changed pages over the list, like the store does.
List<CapturePage> _apply(List<CapturePage> all, List<CapturePage> changed) {
  final m = {for (final p in all) p.id: p};
  for (final c in changed) {
    m[c.id] = c;
  }
  return m.values.toList();
}

List<String> _ids(List<CapturePage> all, CaptureSection s) => [for (final p in PageOps.inSection(all, s)) p.id];

void main() {
  const icu = CaptureSection.icu, labs = CaptureSection.labs;
  final start = [_p('a', icu, 0), _p('b', icu, 1), _p('c', icu, 2), _p('x', labs, 0), _p('y', labs, 1)];

  test('drag to reorder inside a section', () {
    final after = _apply(start, PageOps.reorder(start, icu, 0, 2));
    expect(_ids(after, icu), ['b', 'c', 'a']);
    expect([for (final p in PageOps.inSection(after, icu)) p.position], [0, 1, 2]);
  });

  test('reorder with a bad index changes nothing', () {
    expect(PageOps.reorder(start, icu, 0, 9), isEmpty);
    expect(PageOps.reorder(start, icu, 1, 1), isEmpty);
  });

  test('move to another section goes to its end, in order, and closes the gap', () {
    final after = _apply(start, PageOps.move(start, {'c', 'a'}, labs));
    expect(_ids(after, labs), ['x', 'y', 'a', 'c']);
    expect(_ids(after, icu), ['b']);
    expect(PageOps.inSection(after, icu).single.position, 0);
  });

  test('moving into the same section is a no-op', () {
    expect(PageOps.move(start, {'a'}, icu), isEmpty);
  });

  test('remove then undo puts pages back exactly where they were', () {
    final r = PageOps.remove(start, {'b', 'x'});
    var after = _apply(start.where((p) => p.id != 'b' && p.id != 'x').toList(), r.changed);
    expect(_ids(after, icu), ['a', 'c']);
    expect(_ids(after, labs), ['y']);
    after = _apply(after, PageOps.restore(after, r.removed));
    expect(_ids(after, icu), ['a', 'b', 'c']);
    expect(_ids(after, labs), ['x', 'y']);
    expect([for (final p in PageOps.inSection(after, labs)) p.position], [0, 1]);
  });

  test('renumber fixes gaps', () {
    final gappy = [_p('a', icu, 0), _p('b', icu, 5), _p('c', icu, 9)];
    final after = _apply(gappy, PageOps.renumber(gappy));
    expect([for (final p in PageOps.inSection(after, icu)) p.position], [0, 1, 2]);
  });
}
