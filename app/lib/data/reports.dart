// Report logic shared by exports, the case summary and follow-ups. No Flutter UI here, so it is unit-tested.
import '../fields.dart';
import 'store.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "11 Nov 2026" from "2026-11-11".
String niceDate(Object? iso) {
  final d = DateTime.tryParse(iso?.toString() ?? '');
  if (d == null) return iso?.toString() ?? '';
  return '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';
}

DateTime? _date(Object? v) => DateTime.tryParse(v?.toString() ?? '');

/// A field's value as text for reports (dates readable, lists joined).
String showValue(FieldDef f, Object? v) {
  if (!filled(v)) return '';
  if (f.type == 'd') return niceDate(v);
  if (v is List) {
    return v.whereType<Map>().map((r) {
      if (f.k == 'graft_list') {
        return ['${r['conduit'] ?? '?'} → ${r['target'] ?? '?'}', if (filled(r['config'])) r['config']].join(' ');
      }
      if (f.k == 'inr_log') {
        return [niceDate(r['date']), 'INR ${r['inr'] ?? '?'}', if (filled(r['dose'])) '${r['dose']} mg'].join(' ');
      }
      return r.values.where(filled).join(' ');
    }).join('; ');
  }
  return '$v';
}

/// Stable anonymous codes (C-0001…) in order of entry, for exports with names hidden.
Map<String, String> caseCodes(List<CaseRecord> all) {
  final sorted = [...all]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  return {for (var i = 0; i < sorted.length; i++) sorted[i].id: 'C-${(i + 1).toString().padLeft(4, '0')}'};
}

const identifyingKeys = {'mrn', 'name', 'guardian', 'phone'};

class Table2 {
  final String title;
  final List<String> headers;
  final List<List<Object?>> rows;
  const Table2(this.title, this.headers, this.rows);
}

/// Case log: one line per operation — what an auditor, a logbook or an employer asks for.
Table2 caseLog(List<CaseRecord> recs, {required bool hideNames, Map<String, String>? codes}) {
  final c = codes ?? caseCodes(recs);
  final headers = [
    if (hideNames) 'Case' else ...['MR No.', 'Patient'],
    'Age', 'Sex', 'Surgery date', 'Procedure', 'Details', 'Urgency', 'Surgeon', 'Assistant',
    'EuroSCORE II (%)', 'SYNTAX', 'CPB (min)', 'X-clamp (min)', 'LOS (days)', 'Discharge', '30-day mortality',
  ];
  final rows = <List<Object?>>[
    for (final r in recs)
      [
        if (hideNames) c[r.id] else ...[r.mrn, r.name],
        r.data['age'], r.data['sex'], niceDate(r.data['surgery_date']), r.data['procedure_category'],
        r.data['procedure_details'], r.data['urgency'], r.data['surgeon'], r.data['assistant'], r.data['euroscore2'],
        r.data['syntax_score'], r.data['cpb_time'], r.data['xclamp_time'], r.data['los_days'],
        r.data['discharge_status'], r.data['mortality_30d'],
      ],
  ];
  return Table2('Case log', headers, rows);
}

/// Full dataset: every field, one row per operation, plus a dictionary of what each column means.
(Table2, Table2) fullDataset(List<CaseRecord> recs, {required bool hideNames, Map<String, String>? codes}) {
  final c = codes ?? caseCodes(recs);
  final fields = Fields.sections.expand((s) => s.fields).where((f) => !(hideNames && identifyingKeys.contains(f.k))).toList();
  final headers = [if (hideNames) 'case_code', ...fields.map((f) => f.k), 'entered_by_app', 'last_change'];
  final rows = <List<Object?>>[
    for (final r in recs)
      [
        if (hideNames) c[r.id],
        for (final f in fields) f.type == 'l' || f.type == 'd' ? showValue(f, r.data[f.k]) : r.data[f.k],
        r.createdBy, niceDate(r.updatedAt.substring(0, r.updatedAt.length < 10 ? r.updatedAt.length : 10)),
      ],
  ];
  final dict = Table2('Dictionary', ['Column', 'Meaning', 'Section', 'Type', 'Allowed answers / note'], [
    if (hideNames) ['case_code', 'Anonymous case code (same code in every export)', '', 'text', ''],
    for (final s in Fields.sections)
      for (final f in s.fields)
        if (!(hideNames && identifyingKeys.contains(f.k)))
          [
            f.k, f.label, s.title,
            const {'t': 'text', 'n': 'number', 'd': 'date', 's': 'choice', 'ta': 'text', 'l': 'list', 'c': 'calculated'}[f.type],
            f.opts?.join(' | ') ?? f.help ?? '',
          ],
  ]);
  return (Table2('Data', headers, rows), dict);
}

/// RFC 4180 CSV with a BOM so Excel opens Urdu names and symbols correctly.
String toCsv(Table2 t) {
  String cell(Object? v) {
    final s = v?.toString() ?? '';
    return RegExp(r'[",\n\r]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  final b = StringBuffer('﻿')..writeln(t.headers.map(cell).join(','));
  for (final r in t.rows) {
    b.writeln(r.map(cell).join(','));
  }
  return b.toString();
}

// ---------- Follow-up schedule ----------

class FollowupDue {
  final DateTime due;
  final String label;
  const FollowupDue(this.due, this.label);
}

/// Next review for a patient discharged alive: 30 days, 6 months, 1 year, then yearly (up to 10 years).
/// A visit up to 15 days before a review date counts for it. Returns null when no follow-up applies.
FollowupDue? nextFollowup(Map<String, Object?> d) {
  if (d['discharge_status'] != 'Alive') return null;
  if (d['late_death'] == 'Yes' || d['mortality_30d'] == 'Yes') return null;
  final surgery = _date(d['surgery_date']);
  if (surgery == null) return null;
  final last = _date(d['last_followup']);
  final steps = <(int, String)>[
    (30, '30-day review'),
    (182, '6-month review'),
    (365, '1-year review'),
    for (var y = 2; y <= 10; y++) (365 * y, 'Year $y review'),
  ];
  for (final (days, label) in steps) {
    final due = surgery.add(Duration(days: days));
    if (last == null || last.isBefore(due.subtract(const Duration(days: 15)))) return FollowupDue(due, label);
  }
  return null;
}
