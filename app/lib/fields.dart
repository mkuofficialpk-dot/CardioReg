import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;

/// One column of a list field (graft table, INR record).
class FieldCol {
  final String k, label, type;
  final List<String>? opts;
  const FieldCol(this.k, this.label, this.type, this.opts);
  factory FieldCol.fromJson(Map<String, dynamic> j) =>
      FieldCol(j['k'] as String, j['label'] as String, j['type'] as String, (j['opts'] as List?)?.cast<String>());
}

/// One registry field. Types: t text, n number, d date, s choice, ta long text, l list, c calculated.
class FieldDef {
  final String k, label, type, section;
  final List<String>? opts;
  final List<FieldCol>? cols;
  final String? help;
  const FieldDef(this.k, this.label, this.type, this.section, this.opts, this.cols, this.help);
}

class SectionDef {
  final String id, title;
  final List<FieldDef> fields;
  const SectionDef(this.id, this.title, this.fields);
}

/// The same 225-field list as the database (tools/fields.json).
class Fields {
  static List<SectionDef> sections = [];
  static final Map<String, FieldDef> byKey = {};

  static const patientKeys = {'mrn', 'name', 'guardian', 'phone', 'sex', 'city', 'residence', 'education', 'occupation',
    'payment', 'hep_b', 'hep_c', 'rheumatic_history'};
  static const peopleKeys = {'surgeon', 'assistant', 'entered_by'};
  static const peopleColumn = {'surgeon': 'surgeon_id', 'assistant': 'assistant_id', 'entered_by': 'entered_by'};
  static const listTable = {'graft_list': 'grafts', 'inr_log': 'inr_readings'};
  static Set<String> followupKeys = {};

  static Future<void> load() async {
    final raw = jsonDecode(await rootBundle.loadString('assets/fields.json')) as List;
    sections = raw.map((s) {
      final m = s as Map<String, dynamic>;
      final id = m['id'] as String;
      final fs = (m['fields'] as List).map((f) {
        final j = f as Map<String, dynamic>;
        return FieldDef(j['k'] as String, j['label'] as String, j['type'] as String, id,
            (j['opts'] as List?)?.cast<String>(),
            (j['cols'] as List?)?.map((c) => FieldCol.fromJson(c as Map<String, dynamic>)).toList(),
            j['help'] as String?);
      }).toList();
      return SectionDef(id, m['title'] as String, fs);
    }).toList();
    byKey
      ..clear()
      ..addEntries(sections.expand((s) => s.fields).map((f) => MapEntry(f.k, f)));
    followupKeys = sections.firstWhere((s) => s.id == 'fu').fields.map((f) => f.k).toSet();
  }

  /// Which table a field is stored in.
  static String table(String k) {
    if (patientKeys.contains(k)) return 'patients';
    if (followupKeys.contains(k)) return 'followups';
    return 'operations';
  }

  /// Operation columns the app writes (not calculated, not people, not lists, not follow-up).
  static Iterable<FieldDef> get operationInputs => byKey.values.where((f) =>
      f.type != 'c' && f.type != 'l' && !patientKeys.contains(f.k) && !peopleKeys.contains(f.k) && !followupKeys.contains(f.k));

  static int get inputCount => byKey.values.where((f) => f.type != 'c').length;
}
