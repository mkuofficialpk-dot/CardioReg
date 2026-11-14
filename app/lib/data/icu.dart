// ICU stay: one timeline per operation, stored in record.data['_icu'].
// Everything here is pure (no Flutter) so every number can be unit-tested.
//
// Shape of data['_icu']:
//   arrival, discharge   'YYYY-MM-DDTHH:MM' (local time, as written on the flow sheet)
//   weight               kg used for doses and urine mL/kg/h (falls back to the pre-op weight)
//   strengths            {drugKey: mg (IU for vasopressin) per 50 mL} — copied when the stay is created,
//                        so later changes to the unit's standard mixes never change old records
//   readings             [{t, hr, sbp, dbp, spo2, e, v, m, support, rbs, urine, drain, drugs:{key: mL/h}, ok}]
//   events               [{t, type, product, units, note, ok}]
//   labs                 [{t, ph, pco2, po2, hco3, be, lactate, na, k, hb, creatinine, urea, tlc, plt, ok}]
//   fluids               [{date, shift, in_iv, in_oral, in_blood, out_urine, out_drain, out_other, ok}]
//   ok = false means the row was read automatically and still needs checking.
import 'dart:convert';
import 'dart:math' as math;

import '../calc/scores.dart' show toNum;

class IcuDrug {
  final String key, name;
  final double single;
  final double? double_;
  final bool iu; // strength in IU, dose in U/kg/min
  final double visFactor; // Gaies 2010 VIS weight; 0 = not part of VIS
  const IcuDrug(this.key, this.name, this.single, this.double_, {this.iu = false, required this.visFactor});
  String get unit => iu ? 'U/kg/min' : 'µg/kg/min';
  String get strengthUnit => iu ? 'IU' : 'mg';
}

/// The unit's standard infusions (all made up to 50 mL), as given by the consultant.
const icuDrugs = [
  IcuDrug('norad', 'Noradrenaline', 4, 8, visFactor: 100),
  IcuDrug('adr', 'Adrenaline', 3, 6, visFactor: 100),
  IcuDrug('dobu', 'Dobutamine', 250, 500, visFactor: 1),
  IcuDrug('dopa', 'Dopamine', 200, 400, visFactor: 1),
  IcuDrug('vaso', 'Vasopressin', 20, null, iu: true, visFactor: 10000),
  IcuDrug('milri', 'Milrinone', 10, null, visFactor: 10),
];
final icuDrugByKey = {for (final d in icuDrugs) d.key: d};

/// Default strength for a new stay: noradrenaline double, everything else single.
Map<String, double> defaultStrengths([Map<String, double>? unitOverrides]) => {
      for (final d in icuDrugs) d.key: unitOverrides?[d.key] ?? (d.key == 'norad' ? d.double_! : d.single),
    };

const icuSupports = ['Ventilator', 'Oxygen', 'Room air'];
const icuShifts = ['07–15', '15–22', '22–07'];
const icuEventTypes = {
  'intubated': 'Intubated',
  'extubated': 'Extubated',
  'reintubated': 'Re-intubated',
  'blood': 'Blood given',
  'theatre': 'Back to theatre',
  'arrhythmia': 'Arrhythmia',
  'other': 'Other',
};
const bloodProducts = ['PRBC', 'FFP', 'Platelets', 'Cryo'];

/// Plausible ranges; values outside are shown red (likely misread or mistyped).
const icuRanges = <String, (double, double)>{
  'hr': (20, 250), 'sbp': (40, 260), 'dbp': (20, 160), 'spo2': (50, 100), 'e': (1, 4), 'v': (1, 5), 'm': (1, 6),
  'rbs': (20, 700), 'urine': (0, 2000), 'drain': (0, 2000), 'drug': (0, 100),
  'ph': (6.5, 8.0), 'pco2': (10, 150), 'po2': (20, 700), 'hco3': (5, 60), 'be': (-30, 30), 'lactate': (0, 30),
  'na': (100, 180), 'k': (1.5, 9), 'hb': (3, 25), 'creatinine': (0.1, 20), 'urea': (2, 400), 'tlc': (0.1, 200),
  'plt': (5, 2000), 'weight': (2, 300),
};

bool outOfRange(String key, Object? v) {
  final n = toNum(v);
  final r = icuRanges[key];
  return n != null && r != null && (n < r.$1 || n > r.$2);
}

// ---------- access helpers ----------

Map<String, Object?>? icuOf(Map<String, Object?> data) {
  final v = data['_icu'];
  return v is Map ? v.cast<String, Object?>() : null;
}

List<Map<String, Object?>> _list(Map<String, Object?> icu, String k) =>
    [for (final e in (icu[k] as List?) ?? const []) if (e is Map) e.cast<String, Object?>()];

DateTime? parseT(Object? v) => v == null ? null : DateTime.tryParse(v.toString());

String fmtT(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}'
    'T${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

double _hours(DateTime a, DateTime b) => b.difference(a).inMinutes / 60;
double _r1(double x) => (x * 10).round() / 10;

List<Map<String, Object?>> sortedByTime(List<Map<String, Object?>> rows) =>
    [...rows.where((r) => parseT(r['t']) != null)]..sort((a, b) => parseT(a['t'])!.compareTo(parseT(b['t'])!));

double? icuWeight(Map<String, Object?> data) {
  final w = toNum(icuOf(data)?['weight']) ?? toNum(data['weight_kg']);
  return w == null || w <= 0 ? null : w;
}

double? strengthOf(Map<String, Object?> icu, String drug) =>
    toNum((icu['strengths'] as Map?)?[drug]) ?? defaultStrengths()[drug];

// ---------- per reading ----------

int? mapOf(Map<String, Object?> r) {
  final s = toNum(r['sbp']), d = toNum(r['dbp']);
  return s == null || d == null ? null : ((s + 2 * d) / 3).round();
}

/// "15", "10T" (intubated: verbal not testable) or null.
String? gcsOf(Map<String, Object?> r) {
  final e = toNum(r['e']), m = toNum(r['m']);
  final vRaw = r['v']?.toString().trim().toUpperCase();
  if (e == null || m == null || vRaw == null || vRaw.isEmpty) return null;
  if (vRaw == 'T') return '${(e + m).toInt()}T';
  final v = toNum(vRaw);
  return v == null ? null : '${(e + v + m).toInt()}';
}

/// Doctor's formula: (mg × 1000 × mL/h) ÷ (50 × 60 × kg) → µg/kg/min. Vasopressin: IU × mL/h ÷ (50 × 60 × kg) → U/kg/min.
double? doseOf(String drug, double? mlh, double? strength, double? kg) {
  final d = icuDrugByKey[drug];
  if (d == null || mlh == null || strength == null || kg == null || kg <= 0) return null;
  return strength * (d.iu ? 1 : 1000) * mlh / (50 * 60 * kg);
}

/// Vasoactive-inotropic score (Gaies 2010): dopamine + dobutamine + 100×adrenaline + 100×noradrenaline
/// + 10×milrinone + 10000×vasopressin (U/kg/min).
double? visOf(Map<String, Object?> icu, Map<String, Object?> r, double? kg) {
  final drugs = (r['drugs'] as Map?) ?? const {};
  if (kg == null) return null;
  var s = 0.0;
  for (final d in icuDrugs) {
    final mlh = toNum(drugs[d.key]);
    if (mlh == null || mlh == 0) continue;
    final dose = doseOf(d.key, mlh, strengthOf(icu, d.key), kg);
    if (dose == null) return null;
    s += d.visFactor * dose;
  }
  return s;
}

bool _onInotrope(Map<String, Object?> r) {
  final drugs = (r['drugs'] as Map?) ?? const {};
  return icuDrugs.any((d) => (toNum(drugs[d.key]) ?? 0) > 0);
}

// ---------- ventilation ----------

class VentEpisode {
  final DateTime start;
  final DateTime? end;
  const VentEpisode(this.start, this.end);
  double? get hours => end == null ? null : _hours(start, end!);
}

/// From intubation/extubation events; if there are none, from the hourly "support" column.
/// A patient who arrives ventilated starts an episode at ICU arrival.
List<VentEpisode> ventEpisodes(Map<String, Object?> icu) {
  final arrival = parseT(icu['arrival']);
  final events = sortedByTime(_list(icu, 'events'))
      .where((e) => const {'intubated', 'extubated', 'reintubated'}.contains(e['type']))
      .toList();
  final out = <VentEpisode>[];
  if (events.isNotEmpty) {
    DateTime? start;
    for (final e in events) {
      final t = parseT(e['t'])!;
      if (e['type'] == 'extubated') {
        final s = start ?? (out.isEmpty ? arrival : null);
        if (s != null && !t.isBefore(s)) out.add(VentEpisode(s, t));
        start = null;
      } else {
        start ??= t;
      }
    }
    if (start != null) out.add(VentEpisode(start, null));
    return out;
  }
  final rs = sortedByTime(_list(icu, 'readings')).where((r) => r['support'] != null).toList();
  DateTime? start;
  for (var i = 0; i < rs.length; i++) {
    final t = parseT(rs[i]['t'])!;
    final vent = rs[i]['support'] == 'Ventilator';
    if (vent && start == null) start = (i == 0 && arrival != null && !arrival.isAfter(t)) ? arrival : t;
    if (!vent && start != null) {
      out.add(VentEpisode(start, t));
      start = null;
    }
  }
  if (start != null) out.add(VentEpisode(start, null));
  return out;
}

// ---------- kidney ----------

/// Longest unbroken run (hours) of hourly urine below [limit] mL/kg/h. Gaps over 3 h break a run.
({double below05, double below03, double anuria, double covered})? _urineRuns(Map<String, Object?> icu, double? kg) {
  if (kg == null) return null;
  final rs = sortedByTime(_list(icu, 'readings')).where((r) => toNum(r['urine']) != null).toList();
  if (rs.isEmpty) return null;
  var b05 = 0.0, b03 = 0.0, b0 = 0.0, r05 = 0.0, r03 = 0.0, r0 = 0.0, covered = 0.0;
  DateTime? prev;
  for (final r in rs) {
    final t = parseT(r['t'])!;
    final gap = prev == null ? 1.0 : _hours(prev, t);
    final dur = gap > 0 && gap <= 3 ? gap : 1.0;
    if (prev != null && (gap <= 0 || gap > 3)) {
      r05 = r03 = r0 = 0;
    }
    final ml = toNum(r['urine'])!;
    final rate = ml / kg / dur;
    covered += dur;
    r05 = rate < 0.5 ? r05 + dur : 0;
    r03 = rate < 0.3 ? r03 + dur : 0;
    r0 = ml == 0 ? r0 + dur : 0;
    b05 = math.max(b05, r05);
    b03 = math.max(b03, r03);
    b0 = math.max(b0, r0);
    prev = t;
  }
  return (below05: b05, below03: b03, anuria: b0, covered: covered);
}

/// KDIGO urine-output stage, or null when there are fewer than 6 hours of urine readings.
int? urineStage(Map<String, Object?> icu, double? kg) {
  final u = _urineRuns(icu, kg);
  if (u == null || u.covered < 6) return null;
  if (u.below03 >= 24 || u.anuria >= 12) return 3;
  if (u.below05 >= 12) return 2;
  if (u.below05 >= 6) return 1;
  return 0;
}

/// KDIGO creatinine stage against the pre-op value, or null without both values.
int? creatinineStage(double? baseline, double? peak) {
  if (baseline == null || peak == null || baseline <= 0) return null;
  final ratio = peak / baseline;
  if (ratio >= 3 || (peak >= 4.0 && peak - baseline >= 0.3)) return 3;
  if (ratio >= 2) return 2;
  if (ratio >= 1.5 || peak - baseline >= 0.3) return 1;
  return 0;
}

double? _maxLab(Map<String, Object?> icu, String k) {
  final v = [for (final l in _list(icu, 'labs')) if (toNum(l[k]) case final n?) n];
  return v.isEmpty ? null : v.reduce(math.max);
}

// ---------- the summary ----------

class IcuSummary {
  final double? icuHours, ventHours, visMax, inotropeHours, peakLactate, peakCreatinine;
  final double? drain12, drain24;
  final bool? reintubated, ventOngoing;
  final int? akiStage, urineAkiStage;
  final List<(String, double)> dailyBalance; // (date, mL)
  final Map<String, int> blood; // product → units
  const IcuSummary({
    this.icuHours, this.ventHours, this.visMax, this.inotropeHours, this.peakLactate, this.peakCreatinine,
    this.drain12, this.drain24, this.reintubated, this.ventOngoing, this.akiStage, this.urineAkiStage,
    this.dailyBalance = const [], this.blood = const {},
  });

  double? cumulativeBalance(int days) =>
      dailyBalance.length < days ? null : dailyBalance.take(days).fold<double>(0, (a, b) => a + b.$2);
}

IcuSummary summarise(Map<String, Object?> data) {
  final icu = icuOf(data);
  if (icu == null) return const IcuSummary();
  final kg = icuWeight(data);
  final arrival = parseT(icu['arrival']), discharge = parseT(icu['discharge']);
  final readings = sortedByTime(_list(icu, 'readings'));

  final eps = ventEpisodes(icu);
  final ongoing = eps.any((e) => e.end == null);
  final ventH = eps.isEmpty || ongoing ? null : _r1(eps.fold<double>(0, (a, e) => a + e.hours!));
  final reint = eps.isEmpty
      ? null
      : _list(icu, 'events').any((e) => e['type'] == 'reintubated') || eps.length > 1
          ? true
          : ongoing
              ? null
              : false;

  double? visMax;
  var inoH = 0.0;
  for (final r in readings) {
    final v = visOf(icu, r, kg);
    if (v != null) visMax = math.max(visMax ?? 0, v);
    if (_onInotrope(r)) inoH += 1;
  }

  double? drainWindow(double h) {
    if (arrival == null) return null;
    final inWin = readings.where((r) {
      final off = _hours(arrival, parseT(r['t'])!);
      return off > 0 && off <= h && toNum(r['drain']) != null;
    }).toList();
    final reaches = readings.any((r) => _hours(arrival, parseT(r['t'])!) >= h - 1 && toNum(r['drain']) != null);
    if (inWin.isEmpty || !reaches) return null;
    return inWin.fold<double>(0, (a, r) => a + toNum(r['drain'])!);
  }

  final byDate = <String, double>{};
  for (final f in _list(icu, 'fluids')) {
    final d = f['date']?.toString();
    if (d == null || d.isEmpty) continue;
    double n(String k) => toNum(f[k]) ?? 0;
    byDate[d] = (byDate[d] ?? 0) + n('in_iv') + n('in_oral') + n('in_blood') - n('out_urine') - n('out_drain') - n('out_other');
  }
  final days = byDate.keys.toList()..sort();

  final blood = <String, int>{};
  for (final e in _list(icu, 'events')) {
    if (e['type'] != 'blood') continue;
    final p = e['product']?.toString() ?? 'PRBC';
    blood[p] = (blood[p] ?? 0) + (toNum(e['units']) ?? 1).round();
  }

  final peakCr = _maxLab(icu, 'creatinine');
  final uStage = urineStage(icu, kg);
  final cStage = creatinineStage(toNum(data['creatinine']), peakCr);
  int? aki = [uStage, cStage].whereType<int>().fold<int?>(null, (a, b) => a == null ? b : math.max(a, b));
  if (data['new_dialysis'] == 'Yes' && aki != null) aki = 3;

  return IcuSummary(
    icuHours: arrival != null && discharge != null && discharge.isAfter(arrival) ? _r1(_hours(arrival, discharge)) : null,
    ventHours: ventH,
    ventOngoing: eps.isEmpty ? null : ongoing,
    reintubated: reint,
    visMax: visMax == null ? null : _r1(visMax),
    inotropeHours: readings.isEmpty ? null : inoH,
    peakLactate: _maxLab(icu, 'lactate'),
    peakCreatinine: peakCr,
    drain12: drainWindow(12),
    drain24: drainWindow(24),
    urineAkiStage: uStage,
    akiStage: aki,
    dailyBalance: [for (final d in days) (d, byDate[d]!)],
    blood: blood,
  );
}

// ---------- writing results into the record ----------

/// Calculated ICU fields (shown in the ICU section, exported, filterable).
Map<String, Object?> icuCalcValues(Map<String, Object?> data) {
  if (icuOf(data) == null) return const {};
  final s = summarise(data);
  Object? n0(double? v) => v == null ? null : (v == v.roundToDouble() ? v.toInt() : v);
  return {
    'icu_vis_max': n0(s.visMax),
    'icu_inotrope_hrs': n0(s.inotropeHours),
    'icu_peak_lactate': n0(s.peakLactate),
    'icu_uo_aki_stage': s.urineAkiStage?.toString(),
    'icu_balance_d1': n0(s.cumulativeBalance(1)),
    'icu_balance_d2': n0(s.cumulativeBalance(2)),
    'icu_balance_d3': n0(s.cumulativeBalance(3)),
    'icu_prbc_units': s.blood['PRBC'],
  };
}

const icuCalcKeys = [
  'icu_vis_max', 'icu_inotrope_hrs', 'icu_peak_lactate', 'icu_uo_aki_stage',
  'icu_balance_d1', 'icu_balance_d2', 'icu_balance_d3', 'icu_prbc_units',
];

/// Existing registry fields the ICU timeline can fill, so nothing is typed twice.
Map<String, Object?> icuFillValues(Map<String, Object?> data) {
  if (icuOf(data) == null) return const {};
  final s = summarise(data);
  Object? n0(double? v) => v == null ? null : (v == v.roundToDouble() ? v.toInt() : v);
  return {
    'icu_hrs': n0(s.icuHours),
    'ventilation_hrs': n0(s.ventHours),
    'reintubation': s.reintubated == null ? null : (s.reintubated! ? 'Yes' : 'No'),
    'drain_12h': n0(s.drain12),
    'drain_24h': n0(s.drain24),
    'peak_creatinine': n0(s.peakCreatinine),
    'aki': s.akiStage == null ? null : (s.akiStage! > 0 ? 'Yes' : 'No'),
    'aki_stage': s.akiStage?.toString(),
  };
}

/// Fills [icuFillValues] into the record without ever overwriting a value someone typed:
/// a field is filled when empty, and kept in step only while it still holds the value the ICU filled.
/// data['_icu_filled'] remembers {field: value written}.
void applyIcu(Map<String, Object?> data) {
  for (final k in icuCalcKeys) {
    data.remove(k);
  }
  final calc = icuCalcValues(data);
  calc.forEach((k, v) {
    if (v != null) data[k] = v;
  });

  final filledBy = ((data['_icu_filled'] as Map?) ?? const {}).cast<String, Object?>();
  final next = <String, Object?>{};
  final fills = icuFillValues(data);
  for (final k in {...fills.keys, ...filledBy.keys}) {
    final want = fills[k];
    final cur = data[k];
    final ours = filledBy.containsKey(k) && _same(cur, filledBy[k]);
    final empty = cur == null || (cur is String && cur.trim().isEmpty);
    if (!(ours || empty)) continue; // someone typed their own value: leave it alone
    if (want == null) {
      if (ours) data.remove(k);
      continue;
    }
    data[k] = want;
    next[k] = want;
  }
  if (next.isEmpty) {
    data.remove('_icu_filled');
  } else {
    data['_icu_filled'] = next;
  }
}

bool _same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b) || (toNum(a) != null && toNum(a) == toNum(b));

/// Fields whose current value came from the ICU timeline (to label them "from ICU").
Set<String> icuFilledKeys(Map<String, Object?> data) {
  final m = ((data['_icu_filled'] as Map?) ?? const {}).cast<String, Object?>();
  return {for (final e in m.entries) if (_same(data[e.key], e.value)) e.key};
}
