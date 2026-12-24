// Data checks used by the record screen (live warnings) and the Data quality view. Pure Dart, unit-tested.
import '../calc/scores.dart' show toNum;
import '../fields.dart';
import '../domain/domain.dart';

/// Values outside these ranges get a gentle "check this" note (never blocked).
const valueRanges = <String, (double, double)>{
  'age': (0, 100), 'height_cm': (40, 220), 'weight_kg': (2, 200), 'creatinine': (0.2, 15), 'hb': (3, 22),
  'hba1c': (3, 20), 'platelets': (10, 1000), 'albumin': (1, 6), 'bilirubin': (0.1, 40), 'inr_preop': (0.8, 10),
  'lvef': (5, 85), 'postop_lvef': (5, 85), 'followup_lvef': (5, 85), 'pasp': (10, 130), 'lvedd': (20, 100),
  'cpb_time': (0, 600), 'xclamp_time': (0, 400), 'lowest_temp': (10, 38), 'lowest_hct': (10, 50),
  'ventilation_hrs': (0, 2000), 'icu_hrs': (0, 3000), 'los_days': (0, 200), 'mv_size': (15, 40), 'av_size': (15, 35),
  'grafts': (0, 8), 'arterial_grafts': (0, 6), 'syntax_score': (0, 120), 'op_duration': (0, 1000),
  'inr_discharge': (0.8, 10), 'peak_creatinine': (0.2, 20), 'drain_24h': (0, 6000),
};

/// Fields research needs on every operation (EuroSCORE II inputs and the outcome).
const keyFields = [
  'age', 'sex', 'surgery_date', 'procedure_category', 'urgency', 'intervention_weight', 'lvef', 'creatinine',
  'discharge_status',
];

class Issue {
  final String key;
  final String message;
  final String kind; // odd | missing | unchecked
  const Issue(this.key, this.message, this.kind);
}

/// Live warning for one field (or null).
String? fieldWarning(String k, Map<String, Object?> d) {
  final f = Fields.byKey[k];
  final raw = d[k];
  final v = toNum(raw);
  if (f?.type == 'n' && filled(raw) && v == null) return 'Not a number';
  final r = valueRanges[k];
  if (v != null && r != null && (v < r.$1 || v > r.$2)) return 'Unusual value — please check';
  if (k == 'xclamp_time') {
    final cpb = toNum(d['cpb_time']);
    if (v != null && cpb != null && v > cpb) return 'Cross-clamp time is longer than bypass time';
  }
  if (k == 'arterial_grafts') {
    final g = toNum(d['grafts']);
    if (v != null && g != null && v > g) return 'More arterial grafts than total grafts';
  }
  final s = DateTime.tryParse('${d['surgery_date'] ?? ''}');
  final a = DateTime.tryParse('${d['admission_date'] ?? ''}');
  final dd = DateTime.tryParse('${d['discharge_date'] ?? ''}');
  if (k == 'discharge_date' && dd != null && s != null && dd.isBefore(s)) return 'Discharge is before surgery';
  if (k == 'surgery_date' && s != null && a != null && s.isBefore(a)) return 'Surgery is before admission';
  if (k == 'surgery_date' && s != null && s.isAfter(DateTime.now().add(const Duration(days: 1)))) return 'Surgery date is in the future';
  if (k == 'death_date') {
    final de = DateTime.tryParse('${d['death_date'] ?? ''}');
    if (de != null && s != null && de.isBefore(s)) return 'Death date is before surgery';
  }
  return null;
}

/// Every issue in one record.
List<Issue> recordIssues(CaseRecord r) {
  final out = <Issue>[];
  for (final s in Fields.sections) {
    if (!r.applies(s)) continue;
    for (final f in s.fields) {
      final w = fieldWarning(f.k, r.data);
      if (w != null && filled(r.data[f.k])) out.add(Issue(f.k, '${f.label}: $w', 'odd'));
    }
  }
  for (final k in keyFields) {
    if (!filled(r.data[k])) out.add(Issue(k, '${Fields.byKey[k]?.label ?? k} is missing', 'missing'));
  }
  for (final k in r.unverified) {
    out.add(Issue(k, k == '_icu' ? 'ICU flow sheet rows were read automatically and not yet checked'
        : '${Fields.byKey[k]?.label ?? k} was filled automatically and not yet checked', 'unchecked'));
  }
  return out;
}
