// Adding the reading of new pages to a section that was already read (design v4 screen 38): the values already
// there stay as they are; new fields are added; a new page that disagrees becomes a red value with the other
// reading shown. ICU rows are merged with the app's own rule (checked rows are never replaced).

import '../../data/icu.dart' show mergeIcu;

class ResultMerge {
  const ResultMerge._();

  static Map<String, Object?> _map(Object? v) => v is Map ? v.cast<String, Object?>() : <String, Object?>{};
  static List<Object?> _list(Object? v) => v is List ? [...v] : <Object?>[];

  /// [old] and [added] are reader results ({"cardioreg", "evidence"}); [offset] = pages the old result covered, so
  /// the new result's page numbers (1, 2, …) become offset + 1, offset + 2, …
  static Map<String, Object?> addPages(Map<String, Object?> old, Map<String, Object?> added, int offset) {
    final oc = {..._map(old['cardioreg'])}, nc = _map(added['cardioreg']);
    final oe = {..._map(old['evidence'])}, ne = _map(added['evidence']);
    final oValues = {..._map(oe['values'])}, nValues = _map(ne['values']);
    final uncertain = {..._list(oc['_uncertain']).map((e) => e.toString())};

    Map<String, Object?> shift(Map<String, Object?> e) {
      final out = {...e};
      if (out['page'] is num) out['page'] = (out['page'] as num).toInt() + offset;
      if (out['sources'] is List) {
        out['sources'] = [for (final s in out['sources'] as List) shift(_map(s))];
      }
      if (out['alternatives'] is List) {
        out['alternatives'] = [for (final a in out['alternatives'] as List) shift(_map(a))];
      }
      return out;
    }

    for (final e in nc.entries) {
      final k = e.key;
      if (k == '_uncertain' || k == '_notes') continue;
      if (k == '_icu') {
        final merged = mergeIcu(oc['_icu'] == null ? null : _map(oc['_icu']), _map(e.value), const {});
        oc['_icu'] = merged.icu;
        continue;
      }
      if (!oc.containsKey(k)) {
        oc[k] = e.value;
        if (nValues[k] != null) oValues[k] = shift(_map(nValues[k]));
        if (_list(nc['_uncertain']).contains(k)) uncertain.add(k);
      } else if ('${oc[k]}' != '${e.value}') {
        // Keep what was read first; show the new page's reading and ask for a look.
        final ev = {..._map(oValues[k])};
        final newSource = _map(nValues[k]);
        final page = (_list(newSource['sources']).map(_map).firstOrNull?['page'] as num?)?.toInt();
        ev['status'] = 'red';
        ev['reasons'] = [
          ..._list(ev['reasons']),
          'pages differ: a new page says ${e.value}',
        ];
        ev['alternatives'] = [
          ..._list(ev['alternatives']),
          {'value': e.value, 'page': page == null ? null : page + offset},
        ];
        oValues[k] = ev;
        uncertain.add(k);
      }
    }

    oe['values'] = oValues;
    oe['icu_rows'] = [..._list(oe['icu_rows']), for (final r in _list(ne['icu_rows'])) shift(_map(r))];
    oe['unreadable'] = [..._list(oe['unreadable']), for (final u in _list(ne['unreadable'])) shift(_map(u))];
    for (final k in const ['warnings', 'problems']) {
      oe[k] = [..._list(oe[k]), ..._list(ne[k])];
    }
    oc['_uncertain'] = uncertain.toList();
    final notes = [oc['_notes'], nc['_notes']].where((n) => n != null && '$n'.trim().isNotEmpty).join('\n');
    if (notes.isNotEmpty) oc['_notes'] = notes;
    return {'cardioreg': oc, 'evidence': oe};
  }
}
