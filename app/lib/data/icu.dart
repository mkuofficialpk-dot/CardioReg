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

/// One hour, event, set of results or shift, or the whole stay.
typedef IcuRow = Map<String, Object?>;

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

// ---------- reading a flow sheet (Claude reply → ICU rows) ----------

const _drugAliases = {
  'norad': ['norad', 'noradrenaline', 'norepinephrine', 'noradr', 'noradren', 'na', 'nor'],
  'adr': ['adr', 'adrenaline', 'adrenalin', 'epinephrine', 'adren', 'epi'],
  'dobu': ['dobu', 'dobutamine', 'dobut'],
  'dopa': ['dopa', 'dopamine', 'dop'],
  'vaso': ['vaso', 'vasopressin', 'vasopresin', 'pitressin'],
  'milri': ['milri', 'milrinone', 'mil'],
};

String _k(Object? s) => s.toString().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

String? drugKey(Object? name) {
  final n = _k(name);
  for (final e in _drugAliases.entries) {
    if (e.value.contains(n)) return e.key;
  }
  for (final e in _drugAliases.entries) {
    if (e.value.any((a) => a.length >= 4 && n.startsWith(a))) return e.key;
  }
  return null;
}

/// "Extubated" written in the row for breathing support: the event it means, or null.
String? tubeEvent(Object? written) => icuSupportOf(written) != null
    ? null
    : _eventAliases.entries.where((e) => e.key.endsWith('tubated') && e.value.contains(_k(written))).map((e) => e.key).firstOrNull;

String? icuSupportOf(Object? v) {
  final n = _k(v);
  if (n.isEmpty) return null;
  if (const ['ventilator', 'vent', 'mv', 'intubated', 'ett', 'invasive', 'ippv', 'simv', 'cmv', 'psv', 'cpapett'].contains(n)) return 'Ventilator';
  if (const ['ra', 'roomair', 'air'].contains(n)) return 'Room air';
  if (const ['oxygen', 'o2', 'nc', 'nasalcannula', 'mask', 'facemask', 'nrb', 'venturi', 'venti', 'vm', 'hfnc', 'niv', 'bipap', 'cpap', 'tpiece'].contains(n)) {
    return 'Oxygen';
  }
  return null;
}

String? _shift(Object? v) {
  final n = _k(v);
  if (const ['0715', '715', '73', '0703', '07001500', '7001500', '0700to1500', '7am3pm', 'morning', 'm', 'day', '1'].contains(n)) return icuShifts[0];
  if (const ['1522', '322', '1510', '311', '15002200', '15002300', '1500to2200', '1500to2300', '3pm11pm', 'evening', 'e', '2'].contains(n)) return icuShifts[1];
  if (const ['2207', '227', '1007', '117', '22000700', '23000700', '2200to0700', '2300to0700', '11pm7am', 'night', 'n', '3'].contains(n)) return icuShifts[2];
  return icuShifts.contains(v?.toString()) ? v.toString() : null;
}

const _eventAliases = {
  'intubated': ['intubated', 'intubation', 'intubate'],
  'extubated': ['extubated', 'extubation', 'extubate'],
  'reintubated': ['reintubated', 'reintubation', 'reintubate'],
  'blood': ['blood', 'bloodgiven', 'transfusion', 'prbc', 'ffp', 'platelets', 'cryo'],
  'theatre': ['theatre', 'backtotheatre', 'reexploration', 'returntotheatre', 'ot', 'reopening'],
  'arrhythmia': ['arrhythmia', 'af', 'vt', 'vf', 'svt', 'chb', 'heartblock'],
  'other': ['other'],
};

const _labAliases = {
  'ph': ['ph'], 'pco2': ['pco2', 'paco2'], 'po2': ['po2', 'pao2'], 'hco3': ['hco3', 'bicarbonate', 'hco3act', 'hco3std', 'chco3st'],
  'be': ['be', 'basedeficit', 'baseexcess', 'beecf', 'beb'], 'lactate': ['lactate', 'lac'], 'na': ['na', 'sodium'],
  'k': ['k', 'potassium'], 'hb': ['hb', 'haemoglobin', 'hemoglobin'], 'creatinine': ['creatinine', 'creat', 'cr'],
  'urea': ['urea', 'bun'], 'tlc': ['tlc', 'wbc', 'leucocytes', 'totalleucocytes'], 'plt': ['plt', 'platelets', 'platelet'],
};

/// '2026-11-11T13:00', '2026-11-11 13:00', '11/11/2026 13:00', '11-11-26 1300' → DateTime (day first).
DateTime? parseSheetTime(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  final iso = DateTime.tryParse(s.replaceFirst(' ', 'T'));
  if (iso != null) return DateTime(iso.year, iso.month, iso.day, iso.hour, iso.minute);
  final m = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})[\sT,]+(\d{1,2}):?(\d{2})').firstMatch(s);
  if (m == null) return null;
  var y = int.parse(m[3]!);
  if (y < 100) y += 2000;
  final mo = int.parse(m[2]!), d = int.parse(m[1]!), h = int.parse(m[4]!), mi = int.parse(m[5]!);
  if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 24 || mi > 59) return null;
  return DateTime(y, mo, d).add(Duration(hours: h, minutes: mi));
}

Object? _numIn(Object? raw) {
  if (raw == null) return null;
  if (raw is num) return raw == raw.roundToDouble() ? raw.toInt() : raw;
  var text = raw.toString().trim();
  if (RegExp(r'^\d{1,3}(,\d{3})+(\.\d+)?$').hasMatch(text)) text = text.replaceAll(',', ''); // "1,200" is not 1
  final m = RegExp(r'^\s*-?\d+(\.\d+)?').firstMatch(text);
  if (m == null) return null;
  final n = double.parse(m[0]!.trim());
  return m[1] == null ? n.toInt() : n;
}

/// Cleans the "_icu" object Claude returns. Every row comes in as "to check" (ok: false).
/// Anything that cannot be placed exactly goes into [problems], never guessed.
Map<String, Object?>? normalizeIcu(Object? raw, List<String> problems) {
  if (raw is! Map) {
    problems.add('ICU flow sheet: not in the expected format — left out.');
    return null;
  }
  final out = <String, Object?>{};
  final arrival = parseSheetTime(raw['arrival'] ?? raw['icu_arrival']);
  if (arrival != null) out['arrival'] = fmtT(arrival);
  if ((raw['arrival'] ?? raw['icu_arrival']) != null && arrival == null) {
    problems.add('ICU arrival "${raw['arrival'] ?? raw['icu_arrival']}" is not a clear date and time — left out.');
  }
  final discharge = parseSheetTime(raw['discharge']);
  if (discharge != null) out['discharge'] = fmtT(discharge);
  if (_numIn(raw['weight']) case final w?) out['weight'] = w;

  if (raw['strengths'] is Map) {
    final st = <String, Object?>{};
    (raw['strengths'] as Map).forEach((k, v) {
      final dk = drugKey(k);
      final n = _numIn(v);
      if (dk != null && n != null) st[dk] = n;
    });
    if (st.isNotEmpty) out['strengths'] = st;
  }

  final readings = <Map<String, Object?>>[];
  for (final r in (raw['readings'] as List?) ?? const []) {
    if (r is! Map) continue;
    final t = parseSheetTime(r['t'] ?? r['time']);
    if (t == null) {
      problems.add('ICU: a reading without a clear time was left out (${r['t'] ?? r['time'] ?? 'no time'}).');
      continue;
    }
    final row = <String, Object?>{'t': fmtT(t), 'ok': false};
    for (final k in const ['hr', 'sbp', 'dbp', 'spo2', 'e', 'm', 'rbs', 'urine', 'drain']) {
      if (_numIn(r[k]) case final n?) row[k] = n;
    }
    final v = r['v']?.toString().trim().toUpperCase();
    if (v == 'T') {
      row['v'] = 'T';
    } else if (_numIn(v) case final n?) {
      row['v'] = n;
    }
    if (icuSupportOf(r['support']) case final s?) row['support'] = s;
    if (r['support'] != null && row['support'] == null) problems.add('ICU ${fmtT(t)}: support "${r['support']}" not recognised — left out.');
    if (r['drugs'] is Map) {
      final drugs = <String, Object?>{};
      (r['drugs'] as Map).forEach((k, val) {
        final dk = drugKey(k);
        final n = _numIn(val);
        if (dk == null) {
          problems.add('ICU ${fmtT(t)}: drug "$k" is not in the ICU drug list — left out.');
        } else if (n != null) {
          drugs[dk] = n;
        }
      });
      if (drugs.isNotEmpty) row['drugs'] = drugs;
    }
    if (row.length > 2) readings.add(row);
  }
  if (readings.isNotEmpty) out['readings'] = sortedByTime(readings);

  final events = <Map<String, Object?>>[];
  for (final e in (raw['events'] as List?) ?? const []) {
    if (e is! Map) continue;
    final t = parseSheetTime(e['t'] ?? e['time']);
    final type = _eventAliases.entries.where((a) => a.value.contains(_k(e['type']))).map((a) => a.key).firstOrNull;
    if (t == null || type == null) {
      problems.add('ICU event "${e['type']}" at "${e['t'] ?? e['time']}" could not be placed — left out.');
      continue;
    }
    final row = <String, Object?>{'t': fmtT(t), 'type': type, 'ok': false};
    if (type == 'blood') {
      final p = e['product']?.toString() ?? '';
      row['product'] = bloodProducts.firstWhere((b) => _k(b) == _k(p), orElse: () => 'PRBC');
      row['units'] = _numIn(e['units']) ?? 1;
    }
    if ((e['note'] ?? '').toString().trim().isNotEmpty) row['note'] = e['note'].toString().trim();
    events.add(row);
  }
  if (events.isNotEmpty) out['events'] = sortedByTime(events);

  final labs = <Map<String, Object?>>[];
  for (final l in (raw['labs'] as List?) ?? const []) {
    if (l is! Map) continue;
    final t = parseSheetTime(l['t'] ?? l['time']);
    if (t == null) {
      problems.add('ICU: a lab result without a clear time was left out.');
      continue;
    }
    final row = <String, Object?>{'t': fmtT(t), 'ok': false};
    l.forEach((k, v) {
      final key = _labAliases.entries.where((a) => a.value.contains(_k(k))).map((a) => a.key).firstOrNull;
      if (key != null && _numIn(v) != null) row[key] = _numIn(v);
    });
    if (row.length > 2) labs.add(row);
  }
  if (labs.isNotEmpty) out['labs'] = sortedByTime(labs);

  final fluids = <Map<String, Object?>>[];
  for (final f in (raw['fluids'] as List?) ?? const []) {
    if (f is! Map) continue;
    final d = parseSheetTime('${f['date']} 00:00');
    final sh = _shift(f['shift']);
    if (d == null || sh == null) {
      problems.add('ICU fluids for "${f['date']} ${f['shift']}" could not be placed — left out.');
      continue;
    }
    final row = <String, Object?>{'date': fmtT(d).substring(0, 10), 'shift': sh, 'ok': false};
    for (final k in const ['in_iv', 'in_oral', 'in_blood', 'out_urine', 'out_drain', 'out_other']) {
      if (_numIn(f[k]) case final n?) row[k] = n;
    }
    if (row.length > 3) fluids.add(row);
  }
  if (fluids.isNotEmpty) out['fluids'] = fluids;

  final rows = readings.length + events.length + labs.length + fluids.length;
  if (rows == 0 && arrival == null) {
    problems.add('ICU flow sheet: nothing usable was found.');
    return null;
  }
  return out;
}

class IcuMerge {
  final Map<String, Object?> icu;
  final int added, replaced, keptChecked;
  final String? arrivalConflict;
  const IcuMerge(this.icu, this.added, this.replaced, this.keptChecked, this.arrivalConflict);
}

/// Adds a read flow sheet to the patient's ICU record. Rows already checked by a person are never replaced;
/// unchecked rows at the same time are refreshed. The arrival time is set only if the record has none.
IcuMerge mergeIcu(Map<String, Object?>? existing, Map<String, Object?> incoming, Map<String, double> unitDefaults) {
  final m = existing == null
      ? <String, Object?>{'strengths': unitDefaults, 'readings': <Object?>[], 'events': <Object?>[], 'labs': <Object?>[], 'fluids': <Object?>[]}
      : (jsonDecode(jsonEncode(existing)) as Map).cast<String, Object?>();
  var added = 0, replaced = 0, kept = 0;
  String? conflict;

  final inArr = incoming['arrival']?.toString();
  if (inArr != null) {
    if (m['arrival'] == null) {
      m['arrival'] = inArr;
      m['arrival_ok'] = false;
    } else if (m['arrival'] != inArr) {
      conflict = 'The sheet says ICU arrival ${inArr.replaceFirst('T', ' ')}; the record has '
          '${m['arrival'].toString().replaceFirst('T', ' ')}. The record’s time was kept.';
    }
  }
  if (incoming['discharge'] != null && m['discharge'] == null) m['discharge'] = incoming['discharge'];
  if (incoming['weight'] != null && m['weight'] == null) m['weight'] = incoming['weight'];
  if (incoming['strengths'] is Map) {
    m['strengths'] = {...((m['strengths'] as Map?) ?? unitDefaults), ...(incoming['strengths'] as Map)};
  }

  void mergeList(String list, String Function(Map<String, Object?>) id) {
    final cur = _list(m, list);
    for (final row in _list(incoming, list)) {
      final i = cur.indexWhere((c) => id(c) == id(row));
      if (i < 0) {
        cur.add(row);
        added++;
      } else if (cur[i]['ok'] == false) {
        cur[i] = row;
        replaced++;
      } else {
        kept++;
      }
    }
    m[list] = list == 'fluids' ? cur : sortedByTime(cur);
  }

  mergeList('readings', (r) => '${r['t']}');
  // Two products can be given at the same time.
  mergeList('events', (r) => '${r['t']}|${r['type']}|${r['product'] ?? ''}');
  mergeList('labs', (r) => '${r['t']}');
  mergeList('fluids', (r) => '${r['date']}|${r['shift']}');
  return IcuMerge(m, added, replaced, kept, conflict);
}

/// True while any ICU row (or the arrival time) still needs a person to check it.
bool icuHasUnchecked(Map<String, Object?> data) {
  final icu = icuOf(data);
  if (icu == null) return false;
  if (icu['arrival_ok'] == false) return true;
  return const ['readings', 'events', 'labs', 'fluids'].any((k) => _list(icu, k).any((r) => r['ok'] == false));
}

/// "24 hours, 3 events, 2 ABG/labs, 3 shift totals"
String describeIcu(Map<String, Object?> icu) {
  String n(String k, String one, String many) {
    final c = _list(icu, k).length;
    return c == 0 ? '' : '$c ${c == 1 ? one : many}';
  }

  return [
    n('readings', 'hour', 'hours'), n('events', 'event', 'events'), n('labs', 'ABG / lab', 'ABGs / labs'),
    n('fluids', 'shift total', 'shift totals'),
  ].where((s) => s.isNotEmpty).join(', ');
}

/// The ICU part of the Claude Reader instructions.
String icuReaderInstructions() => '''
ICU FLOW SHEET (only when the photos include an ICU flow sheet)
Add an "_icu" object to the same JSON:
"_icu": {
  "arrival": "YYYY-MM-DD HH:MM",   ← ICU arrival time, usually handwritten at the top of the first sheet
  "readings": [ one object per hourly column:
    {"t": "YYYY-MM-DD HH:MM", "hr": 92, "sbp": 118, "dbp": 64, "spo2": 98, "e": 4, "v": "T", "m": 6,
     "support": "Ventilator | Oxygen | Room air", "rbs": 160, "urine": 80, "drain": 50,
     "drugs": {"norad": 5, "adr": 3, "dobu": 4, "dopa": 0, "vaso": 7, "milri": 3}} ],
  "events": [ {"t": "YYYY-MM-DD HH:MM", "type": "intubated | extubated | reintubated | blood | theatre | arrhythmia | other",
               "product": "PRBC | FFP | Platelets | Cryo", "units": 1, "note": "…"} ],
  "labs": [ {"t": "YYYY-MM-DD HH:MM", "ph": 7.31, "pco2": 38, "po2": 230, "hco3": 19.3, "be": -7, "lactate": 3.8,
             "na": 144, "k": 4.2, "hb": 9.5, "creatinine": 1.2, "urea": 48, "tlc": 11.2, "plt": 154} ],
  "fluids": [ {"date": "YYYY-MM-DD", "shift": "07–15 | 15–22 | 22–07", "in_iv": 100, "in_oral": 400, "in_blood": 0,
               "out_urine": 1300, "out_drain": 250, "out_other": 0} ],
  "strengths": {"norad": 8}   ← only if the sheet says the strength (mg per 50 mL); otherwise leave out
}
ICU RULES
- Use the date written on each sheet with the hour of each column (columns run 07:00 to 06:00; hours after midnight are the next date).
- Drug values are the infusion rate in mL/h exactly as written. Drug keys: norad, adr, dobu, dopa, vaso, milri.
- GCS: "e", "v", "m" as written; verbal "T" when intubated.
- Urine and drain are the amount for that hour (mL).
- "Intubated" on the sheet means support "Ventilator"; "RA" means "Room air"; any oxygen device means "Oxygen".
- tlc and plt in ×10⁹/L (25,400/cmm → 25.4; 221,000/cmm → 221).
- Leave out anything not written. Never fill an hour from the hours around it.
''';

// ---------- time points (research snapshots) ----------

/// Hours after ICU arrival that research tables report.
const icuTimePoints = [0, 1, 2, 6, 12, 24, 48, 72];

class IcuSnapshot {
  final int hour;
  final DateTime? at; // time of the reading used
  final Object? hr, spo2, support;
  final int? map;
  final double? vis, urineRate, cumUrine, cumUrinePerKg, cumDrain, lactate;
  const IcuSnapshot(this.hour,
      {this.at, this.hr, this.spo2, this.support, this.map, this.vis, this.urineRate, this.cumUrine, this.cumUrinePerKg, this.cumDrain, this.lactate});
}

/// The reading nearest to arrival + [hour] (within ±30 min up to 2 h, ±1 h up to 12 h, ±2 h after),
/// plus urine and drain totals from arrival to that hour, and the nearest lactate (±2 h).
IcuSnapshot snapshotAt(Map<String, Object?> data, int hour) {
  final icu = icuOf(data);
  final arrival = icu == null ? null : parseT(icu['arrival']);
  if (icu == null || arrival == null) return IcuSnapshot(hour);
  final target = arrival.add(Duration(hours: hour));
  final tol = hour <= 2 ? 30 : hour <= 12 ? 60 : 120;
  final kg = icuWeight(data);
  final rs = sortedByTime(_list(icu, 'readings'));
  Map<String, Object?>? best;
  var bestD = 1 << 30;
  for (final r in rs) {
    final d = parseT(r['t'])!.difference(target).inMinutes.abs();
    if (d <= tol && d < bestD) {
      best = r;
      bestD = d;
    }
  }
  double? cum(String k) {
    if (hour == 0) return null;
    final inWin = rs.where((r) {
      final off = _hours(arrival, parseT(r['t'])!);
      return off > 0 && off <= hour + 0.01 && toNum(r[k]) != null;
    }).toList();
    final reaches = rs.any((r) => _hours(arrival, parseT(r['t'])!) >= hour - 1 && toNum(r[k]) != null);
    if (inWin.isEmpty || !reaches) return null;
    return inWin.fold<double>(0, (a, r) => a + toNum(r[k])!);
  }

  double? lactate;
  var lD = 1 << 30;
  for (final l in _list(icu, 'labs')) {
    final t = parseT(l['t']);
    final v = toNum(l['lactate']);
    if (t == null || v == null) continue;
    final d = t.difference(target).inMinutes.abs();
    if (d <= 120 && d < lD) {
      lactate = v;
      lD = d;
    }
  }
  final cu = cum('urine');
  final u = best == null ? null : toNum(best['urine']);
  return IcuSnapshot(
    hour,
    at: best == null ? null : parseT(best['t']),
    hr: best?['hr'],
    spo2: best?['spo2'],
    support: best?['support'],
    map: best == null ? null : mapOf(best),
    vis: best == null ? null : visOf(icu, best, kg),
    urineRate: u == null || kg == null ? null : u / kg,
    cumUrine: cu,
    cumUrinePerKg: cu == null || kg == null ? null : cu / kg,
    cumDrain: cum('drain'),
    lactate: lactate,
  );
}
