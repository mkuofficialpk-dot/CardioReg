// What the ICU checking screen shows, worked out from the stay and from what the reader said about each row. No widgets
// here, so every rule can be tested on its own.

import '../../calc/scores.dart' show toNum;
import '../../data/icu.dart';
import '../../features/icu/icu_sheets.dart';
import '../reading/read_result.dart';
import 'value_rows.dart' show redWord;

enum IcuTab {
  hourly('Hourly', 'readings', 'hour'),
  events('Events', 'events', 'event'),
  labs('Labs', 'labs', 'result'),
  fluids('Fluids', 'fluids', 'shift');

  const IcuTab(this.title, this.list, this.one);
  final String title;

  /// The list in the stay, and one of it in words.
  final String list, one;
}

/// One value that needs its own look.
class IcuLook {
  const IcuLook({required this.row, required this.title, required this.value, required this.where, required this.why, required this.word, this.cell});
  final IcuRow row;
  final String title, value;

  /// "10:00, photo 2".
  final String where;

  /// "below the usual 50–100".
  final List<String> why;

  /// The status word.
  final String word;

  /// Which value ("spo2", "drug:norad"), or null for the whole row.
  final String? cell;
}

class IcuCheck {
  IcuCheck(this.stay, Iterable<IcuFlag> rows) : _read = {for (final r in rows) r.id: r};
  final IcuRow stay;
  final Map<String, IcuFlag> _read;

  double? get kg => icuWeight({'_icu': stay});
  DateTime? get arrival => parseT(stay['arrival']);

  /// Where a row was read (its photo and place), if the reader said.
  IcuFlag? sourceOf(IcuTab tab, IcuRow row) => _read[IcuFlag.idOf(tab.list, row)];

  List<IcuRow> rows(IcuTab tab) {
    final all = [for (final r in (stay[tab.list] as List? ?? const [])) if (r is Map) r.cast<String, Object?>()];
    if (tab != IcuTab.fluids) return sortedByTime(all);
    String key(IcuRow f) => '${f['date']}${icuShifts.indexOf('${f['shift']}')}';
    return all..sort((a, b) => key(a).compareTo(key(b)));
  }

  /// Names of the values in a row of this tab, as in its editing sheet.
  static Map<String, String> names(IcuTab tab) => switch (tab) {
        IcuTab.hourly => {
            'hr': 'HR', 'sbp': 'Systolic BP', 'dbp': 'Diastolic BP', 'spo2': 'SpO₂', 'rbs': 'RBS', 'urine': 'Urine', 'drain': 'Drain',
            'e': 'GCS eye', 'v': 'GCS verbal', 'm': 'GCS motor', 'support': 'Support',
            for (final d in icuDrugs) 'drug:${d.key}': d.name,
          },
        IcuTab.events => const {'t': 'Time', 'type': 'Event', 'units': 'Units', 'product': 'Product'},
        IcuTab.labs => {for (final (k, name) in icuLabDefs) k: name.split(' ').first},
        IcuTab.fluids => const {
            'in_iv': 'IV in', 'in_oral': 'Oral in', 'in_blood': 'Blood in',
            'out_urine': 'Urine out', 'out_drain': 'Drain out', 'out_other': 'Other out',
          },
      };

  static const _units = {
    'spo2': '%', 'rbs': 'mg/dL', 'urine': 'mL', 'drain': 'mL', 'in_iv': 'mL', 'in_oral': 'mL', 'in_blood': 'mL', 'out_urine': 'mL', 'out_drain': 'mL', 'out_other': 'mL',
  };

  static Object? valueOf(IcuRow row, String cell) {
    if (!cell.startsWith('drug:')) return row[cell];
    final drugs = row['drugs'];
    return drugs is Map ? drugs[cell.substring(5)] : null;
  }

  /// Outside the usual range: likely misread.
  static bool isOutside(IcuRow row, String cell) => outOfRange(cell.startsWith('drug:') ? 'drug' : cell, valueOf(row, cell));

  static String? _outside(String cell, Object? v) {
    final key = cell.startsWith('drug:') ? 'drug' : cell;
    final range = icuRanges[key], n = toNum(v);
    if (range == null || n == null || !outOfRange(key, v)) return null;
    return '${n < range.$1 ? 'below' : 'above'} the usual ${icuNumber(range.$1)}–${icuNumber(range.$2)}';
  }

  String when(IcuTab tab, IcuRow row) {
    if (tab == IcuTab.fluids) return '${row['shift'] ?? ''}'.trim();
    final t = parseT(row['t']);
    return t == null ? '' : icuClock(t);
  }

  String day(IcuTab tab, IcuRow row) {
    final t = tab == IcuTab.fluids ? DateTime.tryParse('${row['date']}') : parseT(row['t']);
    return t == null ? '' : icuDay(t);
  }

  static String eventName(IcuRow e) => [
        icuEventTypes[e['type']] ?? 'Event',
        if (e['type'] == 'blood') '${e['product'] ?? 'PRBC'}',
      ].join(', ');

  static String eventValue(IcuRow e) {
    final t = parseT(e['t']);
    final units = icuNumber(e['units'] ?? 1);
    return [if (e['type'] == 'blood') '$units ${units == '1' ? 'unit' : 'units'}', if (t != null) icuClock(t)].join(' · ');
  }

  /// What needs a look in an unchecked row: what the reader flagged, and values outside the usual range.
  List<IcuLook> looksOf(IcuTab tab, IcuRow row) {
    if (row['ok'] != false) return const [];
    final read = sourceOf(tab, row);
    final red = <String, List<String>>{};
    if (read != null && read.status == Evidence.red) {
      final known = names(tab);
      for (final e in read.cells.entries) {
        final cell = known.containsKey(e.key) ? e.key : '*';
        (red[cell] ??= []).addAll(e.value.isEmpty ? read.reasons : e.value);
      }
      if (red.isEmpty) red['*'] = [...read.reasons];
    }
    for (final cell in names(tab).keys) {
      final outside = _outside(cell, valueOf(row, cell));
      if (outside == null) continue;
      final why = red[cell] ??= [];
      why
        ..removeWhere((w) => w.toLowerCase().contains('range'))
        ..add(outside);
    }
    final place = [
      if (tab == IcuTab.hourly) '${when(tab, row)}, ${day(tab, row)}' else if (tab == IcuTab.labs) '${when(tab, row)}, ${day(tab, row)}' else day(tab, row),
      if (read?.page != null) 'photo ${read!.page}',
    ].join(', ');
    return [
      for (final e in red.entries)
        () {
          final whole = e.key == '*' || tab == IcuTab.events;
          final unit = _units[e.key];
          final value = icuExact(valueOf(row, e.key));
          return IcuLook(
            row: row,
            cell: e.key == '*' ? null : e.key,
            title: tab == IcuTab.events
                ? eventName(row)
                : whole
                    ? (tab == IcuTab.fluids ? 'Shift ${when(tab, row)}' : 'All of ${when(tab, row)}')
                    : '${names(tab)[e.key]}${tab == IcuTab.fluids ? ', ${when(tab, row)}' : ''}',
            value: tab == IcuTab.events ? eventValue(row) : (whole ? '' : (value.isEmpty ? 'empty' : '$value${unit == null ? '' : ' $unit'}')),
            where: place,
            why: e.value,
            word: e.value.isEmpty ? 'Check' : redWord(e.value),
          );
        }(),
    ];
  }

  List<IcuLook> looks(IcuTab tab) => [for (final r in rows(tab)) ...looksOf(tab, r)];

  bool get arrivalToCheck => stay['arrival'] != null && stay['arrival_ok'] == false;

  /// Rows that can be confirmed together: read, and nothing about them is red.
  int bulk(IcuTab tab) =>
      rows(tab).where((r) => r['ok'] == false && looksOf(tab, r).isEmpty).length + (tab == IcuTab.hourly && arrivalToCheck ? 1 : 0);

  int toCheck(IcuTab tab) => rows(tab).where((r) => r['ok'] == false).length + (tab == IcuTab.hourly && arrivalToCheck ? 1 : 0);

  /// The stay after "I checked all" on [tab]. Red rows keep waiting for their own tap.
  IcuRow confirmAll(IcuTab tab) => {
        ...stay,
        tab.list: [for (final r in rows(tab)) r['ok'] == false && looksOf(tab, r).isEmpty ? {...r, 'ok': true} : r],
      }..removeWhere((k, _) => tab == IcuTab.hourly && k == 'arrival_ok');

  /// The stay with [row] replaced by [edited] (an answer of a sheet in icu_sheets.dart), or added when [row] is null.
  IcuRow withRow(IcuTab tab, IcuRow? row, IcuRow edited) {
    final list = rows(tab);
    if (row != null) {
      final i = list.indexWhere((r) => identical(r, row) || '$r' == '$row');
      if (i >= 0) list.removeAt(i);
    }
    if (edited['_delete'] != true) list.add(edited);
    return {...stay, tab.list: tab == IcuTab.fluids ? list : sortedByTime(list)};
  }
}
