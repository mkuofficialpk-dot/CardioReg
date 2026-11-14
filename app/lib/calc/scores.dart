// Calculated fields. Pure Dart, no Flutter, so they are unit-tested in CI.
// Ported one-to-one from CardioReg v1 (checked against the same reference values).
import 'dart:math' as math;

import '../data/icu.dart' show applyIcu;

/// Reads a number from a form value ("1.4", 1.4, "", null).
double? toNum(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  final s = v.toString().trim();
  if (s.isEmpty) return null;
  return double.tryParse(s);
}

double r1(double x) => (x * 10).round() / 10;
double r2(double x) => (x * 100).round() / 100;

double? bmi(Map<String, Object?> f) {
  final h = toNum(f['height_cm']), w = toNum(f['weight_kg']);
  if (h == null || w == null || h <= 50 || w <= 0) return null;
  return r1(w / math.pow(h / 100, 2));
}

/// Mosteller.
double? bsa(Map<String, Object?> f) {
  final h = toNum(f['height_cm']), w = toNum(f['weight_kg']);
  if (h == null || w == null || h <= 50 || w <= 0) return null;
  return r2(math.sqrt(h * w / 3600));
}

/// Cockcroft–Gault, mL/min.
double? crcl(Map<String, Object?> f) {
  final a = toNum(f['age']), w = toNum(f['weight_kg']), c = toNum(f['creatinine']);
  final sex = f['sex'];
  if (a == null || w == null || w == 0 || c == null || c == 0 || sex == null || sex == '') return null;
  return ((140 - a) * w * (sex == 'Female' ? 0.85 : 1) / (72 * c)).roundToDouble();
}

String? syntaxCategory(Map<String, Object?> f) {
  final s = toNum(f['syntax_score']);
  if (s == null) return null;
  if (s <= 22) return 'Low (≤22)';
  if (s <= 32) return 'Intermediate (23–32)';
  return 'High (≥33)';
}

int lvGrade(Map<String, Object?> f) {
  final lv = f['lv_function']?.toString() ?? '';
  if (lv.isNotEmpty) {
    if (lv.startsWith('Moderate')) return 1;
    if (lv.startsWith('Poor')) return 2;
    if (lv.startsWith('Very')) return 3;
    return 0;
  }
  final e = toNum(f['lvef']);
  if (e == null) return 0;
  return e > 50 ? 0 : e > 30 ? 1 : e > 20 ? 2 : 3;
}

/// EuroSCORE II (Nashef et al., 2012). Returns predicted mortality in %, or null if
/// age, sex, urgency or weight of intervention is missing.
double? euroscore2(Map<String, Object?> f) {
  final age = toNum(f['age']);
  final sex = f['sex'], urg = f['urgency'], wt = f['intervention_weight'];
  if (age == null || sex == null || sex == '' || urg == null || urg == '' || wt == null || wt == '') return null;
  bool yes(String k) => f[k] == 'Yes';
  var lp = -5.324537;
  lp += 0.0285181 * (age <= 60 ? 1 : age - 59);
  if (sex == 'Female') lp += 0.2196434;
  if (yes('dialysis')) {
    lp += 0.6421508;
  } else {
    final cc = toNum(f['crcl']) ?? crcl(f);
    if (cc != null) {
      if (cc <= 50) {
        lp += 0.8592256;
      } else if (cc <= 85) {
        lp += 0.303553;
      }
    }
  }
  if (yes('pvd')) lp += 0.5360268;
  if (yes('poor_mobility')) lp += 0.2407181;
  if (yes('prior_cardiac_surgery') || yes('redo')) lp += 1.118599;
  if (yes('copd')) lp += 0.1886564;
  if (yes('endocarditis')) lp += 0.6194522;
  if (yes('critical_preop')) lp += 1.086517;
  if (f['diabetes'] == 'Insulin') lp += 0.3542749;
  lp += const {'II': 0.1070545, 'III': 0.2958358, 'IV': 0.5597929}[f['nyha']] ?? 0;
  if (f['ccs'] == '4') lp += 0.2226147;
  lp += const [0.0, 0.3150652, 0.8084096, 0.9346919][lvGrade(f)];
  if (const {'≤21 days', '22–90 days', 'Within 21 days'}.contains(f['prior_mi'])) lp += 0.1528943;
  final pa = toNum(f['pasp']);
  if (pa != null) {
    if (pa >= 55) {
      lp += 0.3491475;
    } else if (pa >= 31) {
      lp += 0.1788899;
    }
  }
  lp += const {'Urgent': 0.3174673, 'Emergency': 0.7039121, 'Salvage': 1.362947}[urg] ?? 0;
  lp += const {'Single non-CABG': 0.0062118, 'Two procedures': 0.5521478, 'Three or more': 0.9724533}[wt] ?? 0;
  if (yes('thoracic_aorta')) lp += 0.6527205;
  return r2(100 / (1 + math.exp(-lp)));
}

/// "2.5–3.5" → (2.5, 3.5).
(double, double)? parseRange(Object? t) {
  final m = RegExp(r'(\d+(?:\.\d+)?)\D+(\d+(?:\.\d+)?)').firstMatch(t?.toString() ?? '');
  if (m == null) return null;
  return (double.parse(m.group(1)!), double.parse(m.group(2)!));
}

/// Time in therapeutic range, Rosendaal linear interpolation, in %.
/// Gaps over 120 days are skipped, as in v1.
double? ttr(Map<String, Object?> f) {
  final rg = parseRange(f['target_inr']);
  final log = f['inr_log'];
  if (rg == null || log is! List) return null;
  final pts = <(int, double)>[];
  final iso = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  for (final r in log) {
    if (r is! Map) continue;
    final d = r['date']?.toString() ?? '';
    final v = toNum(r['inr']);
    if (!iso.hasMatch(d) || v == null) continue;
    final day = DateTime.utc(int.parse(d.substring(0, 4)), int.parse(d.substring(5, 7)), int.parse(d.substring(8, 10)))
            .millisecondsSinceEpoch ~/
        86400000;
    pts.add((day, v));
  }
  if (pts.length < 2) return null;
  pts.sort((a, b) => a.$1.compareTo(b.$1));
  var tot = 0, inR = 0;
  for (var i = 1; i < pts.length; i++) {
    final d = pts[i].$1 - pts[i - 1].$1;
    if (d <= 0 || d > 120) continue;
    for (var j = 0; j < d; j++) {
      final v = pts[i - 1].$2 + (pts[i].$2 - pts[i - 1].$2) * j / d;
      tot++;
      if (v >= rg.$1 && v <= rg.$2) inR++;
    }
  }
  return tot == 0 ? null : (inR / tot * 100).roundToDouble();
}

/// All calculated fields, in dependency order (crcl before EuroSCORE II).
final Map<String, Object? Function(Map<String, Object?>)> calculators = {
  'bmi': bmi,
  'bsa': bsa,
  'crcl': crcl,
  'syntax_category': syntaxCategory,
  'euroscore2': euroscore2,
  'ttr': ttr,
};

/// Writes every calculated value into [f]; removes ones that can no longer be calculated.
void recalc(Map<String, Object?> f) {
  for (final e in calculators.entries) {
    final v = e.value(f);
    if (v == null) {
      f.remove(e.key);
    } else {
      f[e.key] = v is double && (e.key == 'crcl' || e.key == 'ttr') ? v.toInt() : v;
    }
  }
  applyIcu(f); // ICU timeline → ICU results + fills ventilation hours, AKI, drains… (never over typed values)
}
