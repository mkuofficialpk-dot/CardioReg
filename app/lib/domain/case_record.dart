import 'dart:convert';

import '../fields.dart';
import 'follow_up.dart';

/// Keys copied when the same patient has another operation.
const patientKeys = [
  'mrn', 'name', 'guardian', 'age', 'sex', 'phone', 'city', 'residence', 'education', 'occupation', 'payment',
  'height_cm', 'weight_kg', 'rheumatic_history', 'hep_b', 'hep_c',
];

/// One operation of one patient. Values read by a machine stay in [unverified] until a person confirms them.
class CaseRecord {
  final String id;
  Map<String, Object?> data;
  Set<String> unverified;
  String createdAt, updatedAt;
  String? createdBy, updatedBy;

  CaseRecord(this.id, this.data, this.unverified, this.createdAt, this.updatedAt, this.createdBy, this.updatedBy);

  String get mrn => (data['mrn'] ?? '').toString();
  String get name => (data['name'] ?? '').toString();
  String get procedure => (data['procedure_category'] ?? '').toString();
  String get surgeryDate => (data['surgery_date'] ?? '').toString();

  bool applies(SectionDef s) => Fields.sectionApplies(s.id, data['procedure_category'], data['pump']);

  /// Filled / applicable input fields.
  ({int filled, int total}) progress([SectionDef? only]) {
    var f = 0, t = 0;
    for (final s in only == null ? Fields.sections : [only]) {
      if (!applies(s)) continue;
      for (final d in s.fields) {
        if (!d.isInput) continue;
        t++;
        if (filled(data[d.k])) f++;
      }
    }
    return (filled: f, total: t);
  }

  int get completeness {
    final p = progress();
    return p.total == 0 ? 0 : (p.filled * 100 / p.total).round();
  }

  CaseStatus get status {
    if (unverified.isNotEmpty) return CaseStatus.check;
    if (!filled(data['surgery_date'])) return CaseStatus.draft;
    final fu = nextFollowup(data);
    if (fu != null && !fu.due.isAfter(DateTime.now())) return CaseStatus.followup;
    if (filled(data['discharge_status'])) return CaseStatus.complete;
    return CaseStatus.inProgress;
  }

  String get statusLabel => switch (status) {
        CaseStatus.check => '${unverified.length} ${unverified.length == 1 ? 'value' : 'values'} to check',
        CaseStatus.draft => 'Draft',
        CaseStatus.followup => 'Follow-up due',
        CaseStatus.complete => 'Complete',
        CaseStatus.inProgress => '$completeness% filled',
      };

  CaseRecord copy() => CaseRecord(id, jsonDecode(jsonEncode(data)) as Map<String, Object?>, {...unverified}, createdAt,
      updatedAt, createdBy, updatedBy);
}

enum CaseStatus { check, draft, followup, complete, inProgress }
