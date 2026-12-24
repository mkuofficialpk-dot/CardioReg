// The ICU part of an AI's answer: one row per hour, result, event and shift, checked, with the reason for every red
// cell. The cleaning itself is the app's own (normalizeIcu in data/icu.dart); the checks are the lab's (reader/icu/).
//
// Checks only mark. No value is changed, and an hour is never moved to another one.

import '../calc/scores.dart' show toNum;
import '../capture/model/case_facts.dart';
import '../capture/reading/read_result.dart' show IcuFlag;
import '../data/icu.dart';
import '../data/import_parser.dart';
import 'reading_rules.dart';
import 'reply.dart';

/// One row and what is known about it. Cell "*" is the whole row.
class IcuSheetRow {
  IcuSheetRow(this.list, this.row, this.box);
  final String list;
  final IcuRow row;
  final List<num>? box;
  final cells = <String, List<String>>{};

  /// A second AI read the same in every cell it was asked about.
  bool agreed = false;

  void flag(String why, [String cell = '*']) {
    final reasons = cells.putIfAbsent(cell, () => []);
    if (!reasons.contains(why)) reasons.add(why);
  }

  bool get isRed => cells.isNotEmpty;
  DateTime? get time => parseT(row['t']);

  Map<String, Object?> get evidence => {
        'list': list,
        'row': row,
        'page': 1,
        'box': box,
        'status': isRed ? 'red' : (agreed ? 'green' : 'amber'),
        'reasons': [...{for (final c in cells.values) ...c}],
        'flags': cells,
      };
}

class IcuSheet {
  IcuSheet(this.icu, this.rows);

  /// In the app's import format.
  final Map<String, Object?> icu;
  final List<IcuSheetRow> rows;

  Iterable<IcuSheetRow> get hours => rows.where((r) => r.list == 'readings');
  bool get hasHours => hours.isNotEmpty;
  List<Map<String, Object?>> get evidence => [for (final r in rows) r.evidence];

  static const _compared = ['hr', 'sbp', 'dbp', 'spo2', 'urine', 'drain', 'e', 'v', 'm'];

  /// Marks every cell where a second AI read something else, and the hours where both agree. Hours are matched by the
  /// clock, not the date, so a misread year in one of them doesn't stop the comparison.
  void compare(IcuSheet second, String by) {
    final others = {for (final r in second.hours) _clock(r.row): r.row};
    for (final r in hours) {
      final other = others[_clock(r.row)];
      if (other == null) continue;
      var same = 0, differs = 0;
      void cell(String name, String title, Object? mine, Object? theirs) {
        if (mine == null || theirs == null) return;
        if ('$mine' == '$theirs' || (toNum(mine) != null && toNum(mine) == toNum(theirs))) {
          same++;
        } else {
          differs++;
          r.flag('$by read $title $theirs', name);
        }
      }

      for (final k in _compared) {
        cell(k, k, r.row[k], other[k]);
      }
      final drugs = mapOrEmpty(r.row['drugs']), theirs = mapOrEmpty(other['drugs']);
      for (final d in drugs.keys) {
        cell('drug:$d', icuDrugByKey[d]?.name ?? d, drugs[d], theirs[d]);
      }
      r.agreed = same > 0 && differs == 0;
    }
  }

  static String _clock(IcuRow r) => '${r['t']}'.substring(11, 16);
}

class IcuPackager {
  const IcuPackager(this.rules);
  final ReadingRules rules;

  /// Null when nothing on the sheet could be used; [problems] then says why.
  IcuSheet? pack(Map<String, Object?> raw, List<String> problems, {CaseDates dates = CaseDates.none}) {
    final sheetDay = _day(raw['sheet_date']);
    final stayDay = DateTime.tryParse(dates.surgery) ?? DateTime.tryParse(dates.admission);
    final notes = _Notes();
    final clean = _tidy(raw, sheetDay ?? stayDay, notes, problems);
    final icu = normalizeIcu(clean, problems);
    if (icu == null) return null;
    final rows = [
      for (final list in const ['readings', 'events', 'labs', 'fluids'])
        for (final row in mapsIn(icu[list])) _row(list, row, notes, guessedFrom: sheetDay == null && stayDay != null),
    ];
    _check(icu, rows, sheetDay);
    return IcuSheet(icu, rows);
  }

  /// The second reader's short answer ([ReadingRules.checkOrder]) in the same shape as a full one.
  IcuSheet? packCheck(Map<String, Object?> reply, {CaseDates dates = CaseDates.none}) {
    final readings = <Map<String, Object?>>[];
    for (final h in reply['hours'] is List ? reply['hours'] as List : const []) {
      if (h is! List || h.isEmpty || h.first == null) continue;
      readings.add({
        't': '${h.first}',
        for (final (i, k) in ReadingRules.checkOrder.indexed) if (i + 1 < h.length) k: h[i + 1],
        'drugs': [
          for (final d in reply['drugs'] is List ? reply['drugs'] as List : const [])
            if (d is List && d.length >= 3 && _clock(d.first) == _clock(h.first)) {'drug': d[1], 'ml_h': d[2]},
        ],
      });
    }
    // Only the clock matters here, so any day will do.
    final day = _day(reply['date']) == null && dates.isEmpty ? const CaseDates(surgery: '2000-01-01') : dates;
    return pack({'sheet_date': reply['date'], 'readings': readings}, [], dates: day);
  }

  static DateTime? _day(Object? raw) {
    final s = '${raw ?? ''}'.trim();
    final iso = s.isEmpty ? null : ImportParser.date(s) ?? ImportParser.date(s.split(RegExp(r'\s+')).first);
    return iso == null ? null : DateTime.parse(iso);
  }

  /// "7", "07", "0700", "7:00" as (hour, minute); null when it is something else.
  static (int, int)? _clock(Object? raw) {
    final m = RegExp(r'^(\d{1,2})(?::?(\d{2}))?(?::\d{2})?\s*(?:h|hrs?)?$', caseSensitive: false).firstMatch('${raw ?? ''}'.trim());
    if (m == null) return null;
    final h = int.parse(m[1]!), min = int.parse(m[2] ?? '0');
    return h > 24 || min > 59 ? null : (h % 24, min);
  }

  /// A time as the app writes it. An hour without a date is put on the sheet's [day]; the sheet runs from 07:00 to 06:00,
  /// so the hours after midnight are on the next one.
  static Object? _time(Object? raw, DateTime? day) {
    if (parseSheetTime(raw) case final t?) return fmtT(t);
    final c = _clock(raw);
    if (c == null || day == null) return raw;
    return fmtT(DateTime(day.year, day.month, day.day + (c.$1 < 7 ? 1 : 0), c.$1, c.$2));
  }

  static bool _blank(Object? v) => v == null || (v is String && v.trim().isEmpty) || (v is List && v.isEmpty);

  /// The AI's shape (lists of drugs, bare hours, "120/80") to the app's import shape.
  Map<String, Object?> _tidy(Map<String, Object?> raw, DateTime? day, _Notes notes, List<String> problems) {
    final hours = <Map<String, Object?>>[], events = <Map<String, Object?>>[];
    final seen = <Object?>{};
    var empty = 0;
    for (final r in mapsIn(raw['readings'])) {
      if (![...ReadingRules.hourKeys, 'drugs'].any((k) => !_blank(r[k]))) {
        empty++;
        continue;
      }
      final t = _time(r['t'], day);
      if (!seen.add(t)) {
        problems.add('ICU $t: two columns with the same hour. The second was left out.');
        continue;
      }
      final row = {for (final e in r.entries) if (!_blank(e.value)) e.key: e.value}..['t'] = t;
      final bp = RegExp(r'^\s*(\d{2,3})\s*/\s*(\d{2,3})\s*$').firstMatch('${r['sbp'] ?? ''}');
      if (bp != null) {
        row['sbp'] = bp[1];
        if (_blank(r['dbp'])) row['dbp'] = bp[2];
      }
      final tube = tubeEvent(r['support']);
      if (tube != null) {
        row.remove('support');
        if (!events.any((e) => e['type'] == tube)) events.add({'t': t, 'type': tube, 'note': 'written as "${r['support']}" in the support row'});
      }
      final drugs = <String, Object?>{};
      for (final d in mapsIn(r['drugs'])) {
        final name = '${d['drug'] ?? ''}'.trim();
        if (name.isEmpty || _blank(d['ml_h'])) continue;
        final key = drugKey(name) ?? name;
        if (drugs.containsKey(key) && '${drugs[key]}' != '${d['ml_h']}') {
          problems.add('ICU $t: two rates for $name (${drugs[key]} and ${d['ml_h']}). The first was kept.');
        } else {
          drugs[key] = d['ml_h'];
        }
      }
      row['drugs'] = drugs;
      hours.add(row);
      notes.add('readings', t, null, r);
    }
    if (empty > 0) problems.add('ICU: $empty hour ${empty == 1 ? 'column' : 'columns'} came back with a time but no values.');

    // A tube event with its own line on the sheet wins over one guessed from the support row.
    final own = mapsIn(raw['events']);
    List<Map<String, Object?>> timed(String list, List<Map<String, Object?>> rows) => [
          for (final r in rows)
            () {
              final t = _time(r['t'], day);
              notes.add(list, t, r['type'], r);
              return {for (final e in r.entries) if (!_blank(e.value)) e.key: e.value, 't': t};
            }(),
        ];
    final fluids = [
      for (final f in mapsIn(raw['fluids']))
        {...f, 'date': ImportParser.date(f['date'] ?? '') ?? (_blank(f['date']) && day != null ? fmtT(day).substring(0, 10) : f['date'])},
    ];
    for (final f in fluids) {
      notes.add('fluids', f['date'], f['shift'], f);
    }
    return {
      if (!_blank(raw['arrival'])) 'arrival': _time(raw['arrival'], day),
      if (!_blank(raw['discharge'])) 'discharge': raw['discharge'],
      if (!_blank(raw['weight'])) 'weight': raw['weight'],
      'strengths': {for (final s in mapsIn(raw['strengths'])) '${s['drug']}': s['mg_per_50ml']},
      'readings': hours,
      'events': [
        ...timed('events', own),
        for (final e in events) if (!own.any((o) => tubeEvent(o['type']) == e['type'])) e,
      ],
      'labs': timed('labs', mapsIn(raw['labs'])),
      'fluids': fluids,
    };
  }

  IcuSheetRow _row(String list, IcuRow row, _Notes notes, {required bool guessedFrom}) {
    final from = notes.of(list, row);
    final out = IcuSheetRow(list, row, boxIn(from?['box']));
    for (final u in from?['unsure'] is List ? from!['unsure'] as List : const []) {
      out.flag('the reader was not sure', _cellName('$u', row));
    }
    if (guessedFrom) out.flag('no date is written on the sheet: the day of surgery was taken');
    return out;
  }

  /// "Nor-Adr" is the noradrenaline cell; "drugs" is every drug.
  static String _cellName(String key, IcuRow row) {
    final k = key.trim().toLowerCase();
    if (row.containsKey(k) && k != 'drugs') return k;
    if (k == 'drug' || k == 'drugs') return 'drug:*';
    final d = drugKey(k);
    return d == null ? '*' : 'drug:$d';
  }

  // ------------------------------------------------------------------ checks

  void _check(Map<String, Object?> icu, List<IcuSheetRow> rows, DateTime? sheetDay) {
    final arrival = parseT(icu['arrival']), discharge = parseT(icu['discharge']);
    final weight = toNum(icu['weight']);
    DateTime? before;
    for (final r in rows.where((r) => r.list == 'readings')) {
      final t = r.time!, row = r.row;
      if (t.minute != 0) r.flag('not on the hour');
      if (arrival != null && t.isBefore(arrival.subtract(const Duration(minutes: 59)))) r.flag('before the ICU arrival');
      if (discharge != null && t.isAfter(discharge)) r.flag('after the ICU discharge');
      if (sheetDay != null) {
        final days = DateTime.utc(t.year, t.month, t.day).difference(DateTime.utc(sheetDay.year, sheetDay.month, sheetDay.day)).inDays;
        if (days != 0 && days != 1) r.flag('the hour may be on the wrong date');
      }
      if (before != null && t.difference(before).inHours > 6) r.flag('${t.difference(before).inHours} hours after the reading before it');
      before = t;
      _ranges(r, skip: const {'t', 'ok', 'drugs', 'support'});

      final sbp = toNum(row['sbp']), dbp = toNum(row['dbp']);
      if (sbp != null && dbp != null && dbp >= sbp) {
        r
          ..flag('the lower pressure is not below the upper one', 'sbp')
          ..flag('the lower pressure is not below the upper one', 'dbp');
      }
      if (row['v'] == 'T' && const {'Room air', 'Oxygen'}.contains(row['support'])) {
        r.flag('"T" means a tube is in, but the support is ${'${row['support']}'.toLowerCase()}', 'v');
      }
      mapOrEmpty(row['drugs']).forEach((d, rate) {
        final name = icuDrugByKey[d]?.name ?? d;
        if (outOfRange('drug', rate)) return r.flag('$name $rate mL/h is unusual', 'drug:$d');
        final dose = doseOf(d, toNum(rate), strengthOf(icu, d), weight), most = rules.maxDose[d];
        if (dose != null && most != null && dose > most) {
          r.flag('$name $rate mL/h is more than the usual highest dose', 'drug:$d');
        }
      });
    }
    for (final r in rows.where((r) => r.list == 'labs')) {
      _ranges(r, skip: const {'t', 'ok'});
    }
    _shiftTotals(rows, arrival);
  }

  static void _ranges(IcuSheetRow r, {required Set<String> skip}) {
    r.row.forEach((k, v) {
      if (skip.contains(k) || !outOfRange(k, v)) return;
      final (low, high) = icuRanges[k]!;
      r.flag('$v is outside ${_n(low)} to ${_n(high)}', k);
    });
  }

  static String _n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  static const _shiftHours = {'07–15': (7, 15), '15–22': (15, 22), '22–07': (22, 31)};

  /// The hours added up against the shift total written on the sheet. Only when every hour of the shift is there.
  static void _shiftTotals(List<IcuSheetRow> rows, DateTime? arrival) {
    for (final f in rows.where((r) => r.list == 'fluids')) {
      final day = DateTime.tryParse('${f.row['date']}'), hours = _shiftHours[f.row['shift']];
      if (day == null || hours == null) continue;
      final from = DateTime(day.year, day.month, day.day, hours.$1), to = DateTime(day.year, day.month, day.day, hours.$2);
      final first = arrival != null && arrival.isAfter(from) ? arrival : from;
      final expected = to.difference(first).inHours;
      final inShift = [for (final r in rows) if (r.list == 'readings' && !r.time!.isBefore(from) && r.time!.isBefore(to)) r.row];
      if (expected <= 0 || inShift.length < expected) continue;
      for (final (hourly, total, name) in const [('urine', 'out_urine', 'urine'), ('drain', 'out_drain', 'drain')]) {
        final written = toNum(f.row[total]);
        final values = [for (final r in inShift) if (toNum(r[hourly]) case final v?) v];
        if (written == null || values.isEmpty) continue;
        final sum = values.reduce((a, b) => a + b);
        if ((sum - written).abs() > (written * .1 > 20 ? written * .1 : 20)) {
          f.flag('the hours add up to ${_n(sum)} mL of $name, the sheet says ${_n(written)}', total);
        }
      }
    }
  }
}

/// What the AI said about a row beside its values (where it is, what it wasn't sure of), found again after cleaning.
class _Notes {
  final _by = <String, Map<String, Object?>>{};

  static String _id(String list, Object? time, Object? kind) => '$list|$time|${kind ?? ''}';

  void add(String list, Object? time, Object? kind, Map<String, Object?> from) => _by.putIfAbsent(_id(list, time, kind), () => from);

  Map<String, Object?>? of(String list, IcuRow row) => switch (list) {
        // Cleaning may have changed the word for the event or shift; the time finds it then.
        'events' => _by[_id(list, row['t'], row['type'])] ?? _first(list, row['t']),
        'fluids' => _by[_id(list, row['date'], row['shift'])] ?? _first(list, row['date']),
        _ => _by[_id(list, row['t'], null)],
      };

  Map<String, Object?>? _first(String list, Object? time) {
    final found = [for (final e in _by.entries) if (e.key.startsWith('$list|$time|')) e.value];
    return found.length == 1 ? found.single : null;
  }
}
