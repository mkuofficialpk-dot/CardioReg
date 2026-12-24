// ICU research exports: one row per patient (summary + time points) and one row per reading / event / lab.
import '../calc/scores.dart' show toNum;
import 'icu.dart';
import 'reports.dart';
import '../domain/domain.dart';

double? _r(double? v, [int dp = 1]) {
  if (v == null) return null;
  final f = [1, 10, 100, 1000][dp];
  return (v * f).round() / f;
}

List<Object?> _id(CaseRecord r, bool hide, Map<String, String> codes) => hide ? [codes[r.id]] : [r.mrn, r.name];
List<String> _idH(bool hide) => hide ? ['Case'] : ['MR No.', 'Patient'];

/// One row per patient: ICU summary, then HR, MAP, SpO₂, VIS, urine and lactate at 0, 1, 2, 6, 12, 24, 48, 72 h.
Table2 icuTimePointsTable(List<CaseRecord> recs, {required bool hideNames, required Map<String, String> codes}) {
  final withIcu = recs.where((r) => icuOf(r.data) != null).toList();
  final headers = [
    ..._idH(hideNames), 'Surgery date', 'Procedure', 'ICU arrival', 'Weight (kg)',
    'Ventilation (h)', 'Re-intubation', 'ICU stay (h)', 'Max VIS', 'Hours on inotropes', 'AKI stage (KDIGO)',
    'AKI stage by urine', 'Peak lactate', 'Peak creatinine', 'Balance day 1 (mL)', 'Balance to day 2 (mL)',
    'Balance to day 3 (mL)', 'PRBC units in ICU', 'Died in hospital',
    for (final h in icuTimePoints) ...[
      'HR ${h}h', 'MAP ${h}h', 'SpO2 ${h}h', 'Support ${h}h', 'VIS ${h}h', 'Urine mL/kg/h ${h}h',
      if (h > 0) ...['Urine total 0-${h}h (mL)', 'Urine 0-${h}h (mL/kg)', 'Drain total 0-${h}h (mL)'],
      'Lactate ${h}h',
    ],
  ];
  final rows = <List<Object?>>[];
  for (final r in withIcu) {
    final s = summarise(r.data);
    final d = r.data;
    rows.add([
      ..._id(r, hideNames, codes), r.surgeryDate, r.procedure, icuOf(d)!['arrival']?.toString().replaceFirst('T', ' '),
      icuWeight(d), s.ventHours, d['reintubation'], s.icuHours, s.visMax, s.inotropeHours, s.akiStage, s.urineAkiStage,
      s.peakLactate, s.peakCreatinine, s.cumulativeBalance(1), s.cumulativeBalance(2), s.cumulativeBalance(3), s.blood['PRBC'],
      d['discharge_status'] == 'Died' ? 'Yes' : d['discharge_status'] == 'Alive' ? 'No' : null,
      for (final h in icuTimePoints)
        ...() {
          final p = snapshotAt(d, h);
          return [
            p.hr, p.map, p.spo2, p.support, _r(p.vis), _r(p.urineRate, 2),
            if (h > 0) ...[p.cumUrine, _r(p.cumUrinePerKg, 1), p.cumDrain],
            p.lactate,
          ];
        }(),
    ]);
  }
  return Table2('ICU time points', headers, rows);
}

/// Every hourly reading, one row each (long format for detailed analysis).
Table2 icuReadingsTable(List<CaseRecord> recs, {required bool hideNames, required Map<String, String> codes}) {
  final headers = [
    ..._idH(hideNames), 'Time', 'Hours after arrival', 'HR', 'SBP', 'DBP', 'MAP', 'SpO2', 'GCS E', 'GCS V', 'GCS M', 'GCS',
    'Support', 'RBS', 'Urine (mL)', 'Urine (mL/kg/h)', 'Drain (mL)',
    for (final dr in icuDrugs) ...['${dr.name} (mL/h)', '${dr.name} (${dr.unit})'],
    'VIS', 'Checked',
  ];
  final rows = <List<Object?>>[];
  for (final r in recs) {
    final icu = icuOf(r.data);
    if (icu == null) continue;
    final arrival = parseT(icu['arrival']);
    final kg = icuWeight(r.data);
    for (final x in sortedByTime([for (final e in (icu['readings'] as List?) ?? const []) (e as Map).cast<String, Object?>()])) {
      final t = parseT(x['t'])!;
      final drugs = (x['drugs'] as Map?) ?? const {};
      final u = toNum(x['urine']);
      rows.add([
        ..._id(r, hideNames, codes), fmtT(t).replaceFirst('T', ' '),
        arrival == null ? null : _r(t.difference(arrival).inMinutes / 60),
        x['hr'], x['sbp'], x['dbp'], mapOf(x), x['spo2'], x['e'], x['v'], x['m'], gcsOf(x), x['support'], x['rbs'],
        x['urine'], u == null || kg == null ? null : _r(u / kg, 2), x['drain'],
        for (final dr in icuDrugs) ...[
          drugs[dr.key],
          () {
            final dose = doseOf(dr.key, toNum(drugs[dr.key]), strengthOf(icu, dr.key), kg);
            return dose == null ? null : _r(dose, dr.iu ? 3 : 3);
          }(),
        ],
        _r(visOf(icu, x, kg)), x['ok'] == false ? 'No' : 'Yes',
      ]);
    }
  }
  return Table2('ICU hourly readings', headers, rows);
}

Table2 icuEventsTable(List<CaseRecord> recs, {required bool hideNames, required Map<String, String> codes}) {
  final rows = <List<Object?>>[];
  for (final r in recs) {
    final icu = icuOf(r.data);
    if (icu == null) continue;
    final arrival = parseT(icu['arrival']);
    for (final e in sortedByTime([for (final e in (icu['events'] as List?) ?? const []) (e as Map).cast<String, Object?>()])) {
      final t = parseT(e['t'])!;
      rows.add([
        ..._id(r, hideNames, codes), fmtT(t).replaceFirst('T', ' '), arrival == null ? null : _r(t.difference(arrival).inMinutes / 60),
        icuEventTypes[e['type']] ?? e['type'], e['product'], e['units'], e['note'],
      ]);
    }
  }
  return Table2('ICU events', [..._idH(hideNames), 'Time', 'Hours after arrival', 'Event', 'Blood product', 'Units', 'Note'], rows);
}

Table2 icuLabsTable(List<CaseRecord> recs, {required bool hideNames, required Map<String, String> codes}) {
  const keys = ['ph', 'pco2', 'po2', 'hco3', 'be', 'lactate', 'na', 'k', 'hb', 'creatinine', 'urea', 'tlc', 'plt'];
  final rows = <List<Object?>>[];
  for (final r in recs) {
    final icu = icuOf(r.data);
    if (icu == null) continue;
    final arrival = parseT(icu['arrival']);
    for (final l in sortedByTime([for (final e in (icu['labs'] as List?) ?? const []) (e as Map).cast<String, Object?>()])) {
      final t = parseT(l['t'])!;
      rows.add([
        ..._id(r, hideNames, codes), fmtT(t).replaceFirst('T', ' '), arrival == null ? null : _r(t.difference(arrival).inMinutes / 60),
        for (final k in keys) l[k],
      ]);
    }
  }
  return Table2('ICU labs', [
    ..._idH(hideNames), 'Time', 'Hours after arrival',
    'pH', 'pCO2', 'pO2', 'HCO3', 'BE', 'Lactate', 'Na', 'K', 'Hb', 'Creatinine', 'Urea', 'TLC', 'Platelets',
  ], rows);
}
