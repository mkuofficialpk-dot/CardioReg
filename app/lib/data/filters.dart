// Filter rules for Explore. A group is stored as rules (not a list of patients), so saved groups
// include new patients automatically and keep working as fields are added.
import 'dart:convert';

import '../calc/scores.dart' show toNum;
import '../fields.dart';
import 'reports.dart' show niceDate;

/// Extra fields that only exist for filtering and analysis (derived from recorded data).
class Derived {
  static const year = '_surgery_year';
  static const ageGroup = '_age_group';
  static const esBand = '_es_band';
  static const efBand = '_ef_band';
  static const bmiGroup = '_bmi_group';
  static const died = '_died';
  static const hospDeath = '_hosp_death';
  static const visBand = '_vis_band';
  static const ventBand = '_vent_band';

  static const labels = {
    year: 'Year of surgery',
    ageGroup: 'Age group',
    esBand: 'EuroSCORE II band',
    efBand: 'LVEF band',
    bmiGroup: 'BMI group',
    died: 'Died (in hospital or late)',
    hospDeath: 'Died in hospital',
    visBand: 'Max VIS in ICU (band)',
    ventBand: 'Ventilation time (band)',
  };
  static const options = {
    ageGroup: ['Under 40', '40–59', '60–69', '70+'],
    esBand: ['Under 2%', '2–5%', '5–10%', '10% or more'],
    efBand: ['Over 50%', '31–50%', '21–30%', '20% or less'],
    bmiGroup: ['Underweight', 'Normal', 'Overweight', 'Obese (30+)'],
    died: ['Yes', 'No'],
    hospDeath: ['Yes', 'No'],
    visBand: ['No inotropes', 'Under 10', '10–19', '20 or more'],
    ventBand: ['12 h or less', '12–24 h', 'Over 24 h'],
  };

  static Object? value(String key, Map<String, Object?> d) {
    switch (key) {
      case year:
        final s = (d['surgery_date'] ?? '').toString();
        return s.length >= 4 ? s.substring(0, 4) : null;
      case ageGroup:
        final a = toNum(d['age']);
        return a == null ? null : a < 40 ? 'Under 40' : a < 60 ? '40–59' : a < 70 ? '60–69' : '70+';
      case esBand:
        final e = toNum(d['euroscore2']);
        return e == null ? null : e < 2 ? 'Under 2%' : e < 5 ? '2–5%' : e < 10 ? '5–10%' : '10% or more';
      case efBand:
        final e = toNum(d['lvef']);
        return e == null ? null : e > 50 ? 'Over 50%' : e > 30 ? '31–50%' : e > 20 ? '21–30%' : '20% or less';
      case bmiGroup:
        final b = toNum(d['bmi']);
        return b == null ? null : b < 18.5 ? 'Underweight' : b < 25 ? 'Normal' : b < 30 ? 'Overweight' : 'Obese (30+)';
      case died:
        if (d['discharge_status'] == 'Died' || d['mortality_30d'] == 'Yes' || d['late_death'] == 'Yes') return 'Yes';
        if (filled(d['discharge_status'])) return 'No';
        return null;
      case hospDeath:
        // What EuroSCORE II predicts: death before leaving hospital. Late deaths are not counted.
        final ds = d['discharge_status'];
        return ds == 'Died' ? 'Yes' : ds == 'Alive' ? 'No' : null;
      case visBand:
        final v = toNum(d['icu_vis_max']);
        return v == null ? null : v == 0 ? 'No inotropes' : v < 10 ? 'Under 10' : v < 20 ? '10–19' : '20 or more';
      case ventBand:
        final h = toNum(d['ventilation_hrs']);
        return h == null ? null : h <= 12 ? '12 h or less' : h <= 24 ? '12–24 h' : 'Over 24 h';
    }
    return null;
  }
}

/// Value of any field, recorded or derived.
Object? valueOf(String key, Map<String, Object?> d) => key.startsWith('_') ? Derived.value(key, d) : d[key];

String labelOf(String key) => Derived.labels[key] ?? Fields.byKey[key]?.label ?? key;

/// What kind of control a field gets.
enum Kind { choice, number, date, text, list }

Kind kindOf(String key) {
  if (key == Derived.year || Derived.options.containsKey(key)) return Kind.choice;
  final f = Fields.byKey[key];
  if (f == null) return Kind.text;
  switch (f.type) {
    case 's':
      return Kind.choice;
    case 'n':
      return Kind.number;
    case 'c':
      return key == 'syntax_category' ? Kind.choice : Kind.number;
    case 'd':
      return Kind.date;
    case 'l':
      return Kind.list;
    default:
      return Kind.text;
  }
}

/// One condition on one field.
class Cond {
  final String key;
  final String op; // in | range | dates | contains | missing | filled
  final List<String> values;
  final double? min, max;
  final String? from, to; // ISO dates
  final String? text;
  final String? label; // preset wording, e.g. "under 2%"

  const Cond(this.key, this.op, {this.values = const [], this.min, this.max, this.from, this.to, this.text, this.label});

  bool test(Map<String, Object?> d) {
    final v = valueOf(key, d);
    switch (op) {
      case 'missing':
        return !filled(v);
      case 'filled':
        return filled(v);
      case 'in':
        return filled(v) && values.contains(v.toString());
      case 'range':
        final n = toNum(v);
        if (n == null) return false;
        return (min == null || n >= min!) && (max == null || n <= max!);
      case 'dates':
        final s = (v ?? '').toString();
        if (s.length < 10) return false;
        final day = s.substring(0, 10);
        return (from == null || day.compareTo(from!) >= 0) && (to == null || day.compareTo(to!) <= 0);
      case 'contains':
        return filled(v) && v.toString().toLowerCase().contains((text ?? '').toLowerCase());
    }
    return true;
  }

  /// Whether a record without this value is simply left out (used for the "missing data" warning).
  bool get needsValue => op != 'missing';

  String describe() {
    final l = labelOf(key);
    if (label != null) return '$l is $label';
    String n(double x) => x == x.roundToDouble() ? x.toInt().toString() : x.toString();
    switch (op) {
      case 'missing':
        return '$l is missing';
      case 'filled':
        return '$l is recorded';
      case 'in':
        return values.length == 1 ? '$l is ${values.first}' : '$l is ${values.sublist(0, values.length - 1).join(', ')} or ${values.last}';
      case 'range':
        if (min != null && max != null) return '$l is ${n(min!)}–${n(max!)}';
        if (min != null) return '$l is ${n(min!)} or more';
        return '$l is ${n(max!)} or less';
      case 'dates':
        if (from != null && to != null) return '$l is ${niceDate(from)} – ${niceDate(to)}';
        if (from != null) return '$l is from ${niceDate(from)}';
        return '$l is up to ${niceDate(to)}';
      case 'contains':
        return '$l contains “$text”';
    }
    return l;
  }

  Map<String, Object?> toJson() => {
        'key': key, 'op': op, if (values.isNotEmpty) 'values': values, if (min != null) 'min': min,
        if (max != null) 'max': max, if (from != null) 'from': from, if (to != null) 'to': to, if (text != null) 'text': text,
        if (label != null) 'label': label,
      };

  factory Cond.fromJson(Map j) => Cond(
        j['key'] as String,
        j['op'] as String,
        values: ((j['values'] as List?) ?? const []).map((e) => e.toString()).toList(),
        min: (j['min'] as num?)?.toDouble(),
        max: (j['max'] as num?)?.toDouble(),
        from: j['from'] as String?,
        to: j['to'] as String?,
        text: j['text'] as String?,
        label: j['label'] as String?,
      );
}

class Query {
  final List<Cond> conds;
  final bool any; // false = match all, true = match any
  const Query([this.conds = const [], this.any = false]);

  bool get isEmpty => conds.isEmpty;

  bool test(Map<String, Object?> d) {
    if (conds.isEmpty) return true;
    return any ? conds.any((c) => c.test(d)) : conds.every((c) => c.test(d));
  }

  Query withCond(Cond c, {int? replace}) {
    final l = [...conds];
    if (replace != null) {
      l[replace] = c;
    } else {
      l.removeWhere((x) => x.key == c.key);
      l.add(c);
    }
    return Query(l, any);
  }

  Query without(int i) => Query([...conds]..removeAt(i), any);
  Query withAny(bool v) => Query(conds, v);

  String describe() {
    if (conds.isEmpty) return 'All patients';
    return 'Patients where ${conds.map((c) => c.describe()).join(any ? ' or ' : ' and ')}';
  }

  String toJson() => jsonEncode({'any': any, 'conds': conds.map((c) => c.toJson()).toList()});

  factory Query.fromJson(String s) {
    final j = jsonDecode(s) as Map;
    return Query(((j['conds'] as List?) ?? const []).map((c) => Cond.fromJson(c as Map)).toList(), j['any'] == true);
  }
}

/// Distinct recorded values of a field with counts, most common first (for choice lists and text fields).
List<(String, int)> distinctValues(String key, Iterable<Map<String, Object?>> data) {
  final m = <String, int>{};
  for (final d in data) {
    final v = valueOf(key, d);
    if (!filled(v)) continue;
    m[v.toString()] = (m[v.toString()] ?? 0) + 1;
  }
  final opts = Derived.options[key] ?? Fields.byKey[key]?.opts;
  final out = m.entries.map((e) => (e.key, e.value)).toList();
  if (opts != null) {
    out.sort((a, b) => opts.indexOf(a.$1).compareTo(opts.indexOf(b.$1)));
  } else if (key == Derived.year) {
    out.sort((a, b) => b.$1.compareTo(a.$1));
  } else {
    out.sort((a, b) => b.$2.compareTo(a.$2));
  }
  return out;
}

/// Fields offered for filtering and analysis, in form order, with derived groupings first.
List<String> filterableKeys() => [
      ...Derived.labels.keys,
      for (final s in Fields.sections)
        for (final f in s.fields) f.k,
    ];

/// Ready-made ranges for common numbers: (label, min, max).
const numberPresets = <String, List<(String, double?, double?)>>{
  'age': [('under 40', null, 39), ('40–59', 40, 59), ('60–69', 60, 69), ('70 or over', 70, null)],
  'lvef': [('30% or less', null, 30), ('31–50%', 31, 50), ('over 50%', 51, null)],
  'euroscore2': [('under 2%', null, 1.99), ('2–5%', 2, 4.99), ('5–10%', 5, 9.99), ('10% or more', 10, null)],
  'bmi': [('under 18.5', null, 18.49), ('18.5–24.9', 18.5, 24.99), ('25–29.9', 25, 29.99), ('30 or more', 30, null)],
  'syntax_score': [('22 or less', null, 22), ('23–32', 23, 32), ('33 or more', 33, null)],
  'creatinine': [('2 mg/dL or more', 2, null)],
  'crcl': [('50 or less', null, 50), ('51–85', 51, 85), ('over 85', 86, null)],
  'cpb_time': [('over 120 min', 121, null)],
  'xclamp_time': [('over 90 min', 91, null)],
  'icu_hrs': [('over 48 h', 49, null)],
  'ventilation_hrs': [('over 24 h', 25, null)],
  'los_days': [('over 10 days', 11, null)],
  'ttr': [('under 60%', null, 59), ('60% or more', 60, null)],
  'pasp': [('55 mmHg or more', 55, null)],
  'icu_vis_max': [('under 10', null, 9.99), ('10–19', 10, 19.99), ('20 or more', 20, null)],
  'icu_inotrope_hrs': [('over 24 h', 24.01, null), ('over 48 h', 48.01, null)],
  'icu_peak_lactate': [('4 or more', 4, null)],
  'icu_balance_d1': [('over +1000 mL', 1000.01, null), ('negative', null, -0.01)],
  'icu_balance_d3': [('over +2000 mL', 2000.01, null)],
};
