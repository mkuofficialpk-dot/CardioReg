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
  bool get isCalc => type == 'c';
  bool get isInput => type != 'c';
}

class SectionDef {
  final String id, title;
  final List<FieldDef> fields;
  const SectionDef(this.id, this.title, this.fields);
  int get inputCount => fields.where((f) => f.isInput).length;
}

/// The 225-field registry (assets/fields.json, same list as the v1 web app).
class Fields {
  static List<SectionDef> sections = [];
  static final Map<String, FieldDef> byKey = {};

  static Future<void> load() async => loadFromString(await rootBundle.loadString('assets/fields.json'));

  /// Also used by tests (no Flutter asset bundle there).
  static void loadFromString(String json) {
    final raw = jsonDecode(json) as List;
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
  }

  /// Procedure templates: which sections apply. Hidden sections keep their data.
  static bool sectionApplies(String sectionId, Object? procedure, Object? pump) {
    final p = (procedure ?? '').toString();
    if (p.isEmpty || p == 'Other') return true;
    final cabg = p.contains('CABG');
    final valve = p.contains('Valve');
    switch (sectionId) {
      case 'cabg':
        return cabg;
      case 'valve':
      case 'ac':
        return valve;
      case 'cpb':
        return pump != 'Off-pump';
      default:
        return true;
    }
  }

  static const procedures = ['CABG', 'Valve', 'CABG + Valve', 'Congenital', 'Aortic', 'Other'];

  static const templateNotes = {
    'CABG': 'Shows coronary anatomy, SYNTAX and grafts. Hides valve and anticoagulation.',
    'Valve': 'Shows valve details and anticoagulation with INR tracking. Hides grafts.',
    'CABG + Valve': 'Shows everything for both.',
    'Congenital': 'Hides grafts, valve and anticoagulation sections.',
    'Aortic': 'Hides grafts, valve and anticoagulation sections.',
    'Other': 'Shows all sections.',
  };
}

/// Whether a value counts as filled.
bool filled(Object? v) {
  if (v == null) return false;
  if (v is List) return v.isNotEmpty;
  if (v is Map) return v.isNotEmpty;
  return v.toString().trim().isNotEmpty;
}
