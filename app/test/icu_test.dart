// ICU calculations: doctor's dose formula, VIS, ventilation, KDIGO, fills that never overwrite typed values.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:cardioreg/calc/scores.dart' show recalc;
import 'package:cardioreg/data/icu.dart';
import 'package:cardioreg/data/import_parser.dart';
import 'package:cardioreg/data/icu_export.dart';
import 'package:cardioreg/data/filters.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/fields.dart';

Map<String, Object?> rec({Map<String, Object?>? icu, Map<String, Object?> extra = const {}}) => {
      'weight_kg': 70,
      ...extra,
      '_icu': {'arrival': '2026-11-11T13:00', 'strengths': defaultStrengths(), ...?icu},
    };

List<Map<String, Object?>> hours(int n, Map<String, Object?> Function(int i) f, {int startHour = 14}) => [
      for (var i = 0; i < n; i++)
        {'t': fmtT(DateTime(2026, 11, 11, 13).add(Duration(hours: i + 1 + startHour - 14))), ...f(i)},
    ];

void main() {
  setUpAll(() => Fields.loadFromString(File('assets/fields.json').readAsStringSync()));

  group('doses (doctor\'s formula)', () {
    test('noradrenaline single 4 mg/50 mL at 5 mL/h, 70 kg', () {
      expect(doseOf('norad', 5, 4, 70), closeTo(0.095238, 1e-6));
    });
    test('vasopressin 20 IU/50 mL at 7 mL/h, 70 kg (U/kg/min)', () {
      expect(doseOf('vaso', 7, 20, 70), closeTo(0.000666667, 1e-9));
    });
    test('no weight → no dose', () => expect(doseOf('norad', 5, 4, null), isNull));
    test('defaults: noradrenaline double, others single', () {
      final s = defaultStrengths();
      expect(s['norad'], 8);
      expect(s['adr'], 3);
      expect(s['dobu'], 250);
      expect(s['vaso'], 20);
    });
  });

  test('VIS = 100×noradrenaline + dobutamine', () {
    final d = rec();
    final icu = icuOf(d)!;
    final v = visOf(icu, {'drugs': {'norad': 5, 'dobu': 5}}, 70);
    // norad 8 mg at 5 mL/h = 0.190476 µg/kg/min ×100 = 19.0476; dobu 250 mg at 5 mL/h = 5.952381
    expect(v, closeTo(25.0, 1e-6));
  });

  test('MAP and GCS', () {
    expect(mapOf({'sbp': 120, 'dbp': 60}), 80);
    expect(gcsOf({'e': 4, 'v': 5, 'm': 6}), '15');
    expect(gcsOf({'e': 3, 'v': 'T', 'm': 6}), '9T');
  });

  group('ventilation', () {
    test('arrived ventilated, extubated, re-intubated', () {
      final d = rec(icu: {
        'events': [
          {'t': '2026-11-11T18:00', 'type': 'extubated'},
          {'t': '2026-11-12T02:00', 'type': 'reintubated'},
          {'t': '2026-11-12T06:00', 'type': 'extubated'},
        ],
      });
      final s = summarise(d);
      expect(s.ventHours, 9.0);
      expect(s.reintubated, isTrue);
    });
    test('from the support column when there are no events', () {
      final d = rec(icu: {
        'readings': hours(8, (i) => {'support': i < 4 ? 'Ventilator' : 'Oxygen'}),
      });
      // arrival 13:00 → first non-ventilator reading at 18:00
      expect(summarise(d).ventHours, 5.0);
      expect(summarise(d).reintubated, isFalse);
    });
    test('still ventilated → not filled', () {
      final d = rec(icu: {'readings': hours(3, (_) => {'support': 'Ventilator'})});
      expect(summarise(d).ventHours, isNull);
      expect(summarise(d).ventOngoing, isTrue);
    });
  });

  group('KDIGO', () {
    test('urine: 7 h below 0.5 mL/kg/h → stage 1', () {
      final d = rec(icu: {'readings': hours(7, (_) => {'urine': 30})});
      expect(urineStage(icuOf(d)!, 70), 1);
    });
    test('urine: 13 h below 0.5 → stage 2', () {
      final d = rec(icu: {'readings': hours(13, (_) => {'urine': 30})});
      expect(urineStage(icuOf(d)!, 70), 2);
    });
    test('urine: 12 h anuria → stage 3', () {
      final d = rec(icu: {'readings': hours(12, (_) => {'urine': 0})});
      expect(urineStage(icuOf(d)!, 70), 3);
    });
    test('urine: good output → 0; under 6 h of data → unknown', () {
      expect(urineStage(icuOf(rec(icu: {'readings': hours(8, (_) => {'urine': 80})}))!, 70), 0);
      expect(urineStage(icuOf(rec(icu: {'readings': hours(4, (_) => {'urine': 10})}))!, 70), isNull);
    });
    test('a gap over 3 h breaks a low-urine run', () {
      final rows = [...hours(5, (_) => {'urine': 20}), ...hours(5, (_) => {'urine': 20}, startHour: 24)];
      expect(urineStage(icuOf(rec(icu: {'readings': rows}))!, 70), 0);
    });
    test('creatinine against pre-op', () {
      expect(creatinineStage(1.0, 1.2), 0);
      expect(creatinineStage(1.0, 1.3), 1);
      expect(creatinineStage(1.0, 2.1), 2);
      expect(creatinineStage(1.0, 3.1), 3);
      expect(creatinineStage(null, 3.1), isNull);
    });
  });

  test('drains 12 h, fluid balance and blood', () {
    final d = rec(icu: {
      'readings': hours(24, (_) => {'drain': 50}),
      'fluids': [
        {'date': '2026-11-11', 'shift': '07–15', 'in_iv': 1000, 'out_urine': 600},
        {'date': '2026-11-11', 'shift': '15–22', 'in_iv': 800, 'out_urine': 900, 'out_drain': 200},
        {'date': '2026-11-12', 'shift': '07–15', 'in_oral': 500, 'out_urine': 700},
      ],
      'events': [
        {'t': '2026-11-11T20:00', 'type': 'blood', 'product': 'PRBC', 'units': 2},
        {'t': '2026-11-12T08:00', 'type': 'blood', 'product': 'FFP', 'units': 2},
      ],
    });
    final s = summarise(d);
    expect(s.drain12, 600);
    expect(s.drain24, 1200);
    expect(s.cumulativeBalance(1), 100);
    expect(s.cumulativeBalance(2), -100);
    expect(s.cumulativeBalance(3), isNull);
    expect(s.blood['PRBC'], 2);
  });

  group('filling existing fields', () {
    Map<String, Object?> ventilated() => rec(icu: {
          'events': [
            {'t': '2026-11-11T19:00', 'type': 'extubated'},
          ],
          'discharge': '2026-11-13T13:00',
        });

    test('fills empty fields and labels them', () {
      final d = ventilated();
      recalc(d);
      expect(d['ventilation_hrs'], 6);
      expect(d['icu_hrs'], 48);
      expect(d['reintubation'], 'No');
      expect(icuFilledKeys(d), containsAll(['ventilation_hrs', 'icu_hrs', 'reintubation']));
    });

    test('never overwrites a typed value', () {
      final d = ventilated()..['ventilation_hrs'] = 7;
      recalc(d);
      expect(d['ventilation_hrs'], 7);
      expect(icuFilledKeys(d).contains('ventilation_hrs'), isFalse);
    });

    test('keeps in step when the ICU record changes, and clears when it is removed', () {
      final d = ventilated();
      recalc(d);
      ((d['_icu'] as Map)['events'] as List)[0] = {'t': '2026-11-11T21:00', 'type': 'extubated'};
      recalc(d);
      expect(d['ventilation_hrs'], 8);
      (d['_icu'] as Map)['events'] = <Object?>[];
      recalc(d);
      expect(d.containsKey('ventilation_hrs'), isFalse);
    });

    test('a value typed after filling wins from then on', () {
      final d = ventilated();
      recalc(d);
      d['ventilation_hrs'] = 10;
      recalc(d);
      ((d['_icu'] as Map)['events'] as List)[0] = {'t': '2026-11-11T21:00', 'type': 'extubated'};
      recalc(d);
      expect(d['ventilation_hrs'], 10);
    });

    test('AKI from urine and pre-op creatinine', () {
      final d = rec(icu: {
        'readings': hours(7, (_) => {'urine': 30}),
        'labs': [
          {'t': '2026-11-12T06:00', 'creatinine': 2.2},
        ],
      }, extra: {'creatinine': 1.0});
      recalc(d);
      expect(d['icu_uo_aki_stage'], '1');
      expect(d['peak_creatinine'], 2.2);
      expect(d['aki_stage'], '2');
      expect(d['aki'], 'Yes');
    });

    test('records without an ICU stay are untouched', () {
      final d = <String, Object?>{'ventilation_hrs': 5};
      recalc(d);
      expect(d, {'ventilation_hrs': 5});
    });
  });
  group('reading a flow sheet', () {
    const reply = """```json
{"mrn": "7591126", "name": "Rahmat Gul",
 "_icu": {"arrival": "11/11/2026 13:00",
  "readings": [
   {"t": "2026-11-11 14:00", "hr": 90, "sbp": 118, "dbp": 67, "spo2": 100, "e": 4, "v": "T", "m": 6, "support": "Intubated", "urine": 150, "drain": 80, "drugs": {"Nor-Adr": 5, "Dobutamine": 4}},
   {"t": "2026-11-11 15:00", "hr": 92, "support": "RA", "drugs": {"Levophed X": 3}},
   {"time": "unclear", "hr": 80}
  ],
  "events": [{"t": "2026-11-11 18:00", "type": "Extubation"}, {"t": "2026-11-11 20:00", "type": "transfusion", "product": "ffp", "units": 2}],
  "labs": [{"t": "2026-11-11 18:59", "pH": 7.316, "pCO2": 38, "Lac": 4.88, "HCO3-act": 18.8}],
  "fluids": [{"date": "11/11/2026", "shift": "7-3", "in_iv": 2000, "out_urine": 1650}]
 },
 "_notes": "test"}
```""";

    test('parses and cleans the ICU part', () {
      final r = ImportParser.parse(reply);
      final icu = r.icu!;
      expect(icu['arrival'], '2026-11-11T13:00');
      final rs = icu['readings'] as List;
      expect(rs.length, 2);
      final first = rs.first as Map;
      expect(first['support'], 'Ventilator');
      expect(first['v'], 'T');
      expect(first['drugs'], {'norad': 5, 'dobu': 4});
      expect(first['ok'], false);
      expect((rs[1] as Map)['support'], 'Room air');
      expect(r.problems.any((p) => p.contains('Levophed')), isTrue);
      expect(r.problems.any((p) => p.contains('without a clear time')), isTrue);
      final ev = icu['events'] as List;
      expect((ev[0] as Map)['type'], 'extubated');
      expect((ev[1] as Map)['product'], 'FFP');
      final lab = (icu['labs'] as List).first as Map;
      expect(lab['ph'], 7.316);
      expect(lab['lactate'], 4.88);
      expect(lab['hco3'], 18.8);
      final f = (icu['fluids'] as List).first as Map;
      expect(f['shift'], '07–15');
      expect(f['date'], '2026-11-11');
      expect(r.values['mrn'], '7591126');
    });

    test('an ICU-only reply is accepted', () {
      final r = ImportParser.parse('{"_icu": {"arrival": "2026-11-11 13:00", "readings": [{"t": "2026-11-11 14:00", "hr": 88}]}}');
      expect(r.values, isEmpty);
      expect(r.icu, isNotNull);
    });

    test('merge never replaces checked rows; arrival kept and flagged', () {
      final existing = <String, Object?>{
        'arrival': '2026-11-11T12:30',
        'readings': [
          {'t': '2026-11-11T14:00', 'hr': 85, 'ok': true},
          {'t': '2026-11-11T15:00', 'hr': 70, 'ok': false},
        ],
      };
      final incoming = <String, Object?>{
        'arrival': '2026-11-11T13:00',
        'readings': [
          {'t': '2026-11-11T14:00', 'hr': 90, 'ok': false},
          {'t': '2026-11-11T15:00', 'hr': 92, 'ok': false},
          {'t': '2026-11-11T16:00', 'hr': 95, 'ok': false},
        ],
      };
      final m = mergeIcu(existing, incoming, defaultStrengths());
      final rs = m.icu['readings'] as List;
      expect(rs.length, 3);
      expect((rs[0] as Map)['hr'], 85);
      expect((rs[1] as Map)['hr'], 92);
      expect(m.added, 1);
      expect(m.replaced, 1);
      expect(m.keptChecked, 1);
      expect(m.icu['arrival'], '2026-11-11T12:30');
      expect(m.arrivalConflict, isNotNull);
    });

    test('new stay: arrival read from the sheet must be checked', () {
      final m = mergeIcu(null, {'arrival': '2026-11-11T13:00'}, defaultStrengths());
      expect(m.icu['arrival_ok'], false);
      expect(icuHasUnchecked({'_icu': m.icu}), isTrue);
      expect(icuHasUnchecked({'_icu': {...m.icu}..remove('arrival_ok')}), isFalse);
    });

    test('reader instructions include the ICU format', () {
      expect(readerInstructions(), contains('"_icu"'));
      expect(readerInstructions(), contains('norad, adr, dobu, dopa, vaso, milri'));
    });
  });
  group('time points and research export', () {
    Map<String, Object?> patient() => rec(icu: {
          'readings': hours(26, (i) => {'hr': 80 + i, 'sbp': 120, 'dbp': 60, 'urine': 70, 'drain': 20, 'drugs': {'norad': i < 6 ? 5 : 0}}),
          'labs': [
            {'t': '2026-11-11T19:10', 'lactate': 3.1},
          ],
        });

    test('nearest reading and running totals', () {
      final d = patient();
      final s6 = snapshotAt(d, 6);
      expect(s6.at, DateTime(2026, 11, 11, 19));
      expect(s6.hr, 85);
      expect(s6.map, 80);
      expect(s6.cumUrine, 420);
      expect(s6.cumUrinePerKg, closeTo(6.0, 1e-9));
      expect(s6.cumDrain, 120);
      expect(s6.lactate, 3.1);
      expect(s6.vis, closeTo(19.0476, 1e-3)); // noradrenaline 5 mL/h for the first 6 readings
      expect(snapshotAt(d, 12).vis, 0);
      expect(snapshotAt(d, 1).vis, closeTo(19.0476, 1e-3));
      expect(snapshotAt(d, 0).at, isNull); // nothing within 30 min of arrival
      expect(snapshotAt(d, 72).at, isNull);
    });

    test('one row per patient; records without ICU are skipped', () {
      final a = CaseRecord('a', patient()..['mrn'] = 'M1', <String>{}, '', '', null, null);
      final b = CaseRecord('b', {'mrn': 'M2'}, <String>{}, '', '', null, null);
      final t = icuTimePointsTable([a, b], hideNames: true, codes: {'a': 'C-001', 'b': 'C-002'});
      expect(t.rows.length, 1);
      expect(t.rows.first.first, 'C-001');
      expect(t.headers.length, t.rows.first.length);
      final long = icuReadingsTable([a, b], hideNames: true, codes: {'a': 'C-001'});
      expect(long.rows.length, 26);
      expect(long.headers.length, long.rows.first.length);
    });

    test('VIS and ventilation bands for Explore', () {
      expect(Derived.value(Derived.visBand, {'icu_vis_max': 0}), 'No inotropes');
      expect(Derived.value(Derived.visBand, {'icu_vis_max': 19.5}), '10–19');
      expect(Derived.value(Derived.visBand, {'icu_vis_max': 25}), '20 or more');
      expect(Derived.value(Derived.ventBand, {'ventilation_hrs': 30}), 'Over 24 h');
      expect(Derived.value(Derived.ventBand, {}), isNull);
    });
  });
}
