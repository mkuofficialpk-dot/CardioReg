// What is asked on each kind of page: the words, the fields and the form of the answer.
//
// The words live in assets/reader/, the same files as the reader lab's, so a better prompt found there is copied here
// without a change to the code.

import 'dart:convert';

import '../capture/model/capture_section.dart';
import '../fields.dart';

class PageType {
  const PageType({required this.label, required this.sections, required this.extraFields, required this.icu, required this.dated, required this.notes});
  final String label;

  /// Sections of the record whose fields may be on this page, and single fields from others.
  final Set<String> sections, extraFields;

  /// Has an hour-by-hour ICU table.
  final bool icu;

  /// A report with a date that says which day its results are from.
  final bool dated;

  /// Advice for this kind of page: abbreviations, usual layouts.
  final String notes;
}

/// A number that can only be in another unit: a TLC of 25400 is per cmm.
class UnitRule {
  const UnitRule(this.from, this.to, this.factor, this.ifAtLeast, this.ifBelow);
  final String from, to;
  final double factor;
  final double? ifAtLeast, ifBelow;

  bool applies(num v) => (ifAtLeast != null && v >= ifAtLeast!) || (ifBelow != null && v > 0 && v < ifBelow!);
}

/// A question about one page and the form its answer must have (JSON schema).
class PageQuestion {
  const PageQuestion(this.words, this.schema);
  final String words;
  final Map<String, Object?> schema;
}

class ReadingRules {
  ReadingRules._(this._types, this._identity, this.units, this.maxDose, this._base, this._icu, this._check);

  static const folder = 'assets/reader';

  /// [load] gives the text of an asset.
  static Future<ReadingRules> load(Future<String> Function(String path) load) async {
    final texts = await Future.wait([
      for (final f in const ['reading_rules.json', 'prompts/page_types.json', 'prompts/base.md', 'prompts/icu.md', 'prompts/check.md'])
        load('$folder/$f'),
    ]);
    final rules = jsonDecode(texts[0]) as Map<String, Object?>, notes = jsonDecode(texts[1]) as Map<String, Object?>;
    final dated = {...rules['dated_page_types'] as List};
    double? num_(Object? v) => (v as num?)?.toDouble();
    return ReadingRules._(
      {
        for (final MapEntry(key: id, value: t as Map) in (rules['page_types'] as Map<String, Object?>).entries)
          id: PageType(
            label: t['label'] as String,
            sections: {...(t['sections'] as List).cast<String>()},
            extraFields: {...?(t['extra_fields'] as List?)?.cast<String>()},
            icu: t['icu'] == true,
            dated: dated.contains(id),
            notes: notes[id] as String? ?? '',
          ),
      },
      {...(rules['identity_fields'] as List).cast<String>()},
      {
        for (final MapEntry(:key, value: r) in (rules['unit_rules'] as Map<String, Object?>).entries)
          if (r is Map) // the file's own note is not a rule
            key: UnitRule(r['from'] as String, r['to'] as String, num_(r['factor'])!, num_(r['if_at_least']), num_(r['if_below'])),
      },
      {for (final e in (rules['max_dose'] as Map<String, Object?>).entries) e.key: num_(e.value)!},
      texts[2],
      texts[3],
      texts[4],
    );
  }

  final Map<String, PageType> _types;
  final Set<String> _identity;
  final Map<String, UnitRule> units;

  /// The highest usual dose of each infusion, in its own unit.
  final Map<String, double> maxDose;
  final String _base, _icu, _check;

  /// The kinds of page a section can hold. Two kinds are asked for together, which saves a request to sort them.
  List<PageType> typesOf(CaptureSection s) => [for (final t in s.pageTypes) _types[t] ?? _types['other']!];

  bool isIdentity(String key) => _identity.contains(key);

  /// What may be asked for: never a name or number of the patient, never what the app works out itself.
  List<FieldDef> fieldsFor(CaptureSection s) {
    final types = typesOf(s);
    return [
      for (final section in Fields.sections)
        for (final f in section.fields)
          if (!f.isCalc && !isIdentity(f.k) && types.any((t) => t.sections.contains(section.id) || t.extraFields.contains(f.k))) f,
    ];
  }

  // ------------------------------------------------------------------ reading a page

  PageQuestion question(CaptureSection s) {
    final types = typesOf(s), fields = fieldsFor(s);
    final icu = types.any((t) => t.icu);
    final advice = [for (final t in types) if (t.notes.isNotEmpty) t.notes, if (icu) _icu].join('\n\n');
    final schema = _pageSchema(fields, icu: icu, dated: types.any((t) => t.dated));
    final words = _fill(_base, {
      'page_label': types.map((t) => t.label).join(' or '),
      'extra': advice.isEmpty ? '' : '\n${advice.trim()}\n',
      'fields': fields.isEmpty ? '(none on this page type — use the icu object)' : _fieldLines(fields),
    });
    return PageQuestion(_withForm(words, schema), schema);
  }

  static String _withForm(String words, Map<String, Object?> schema) =>
      '${words.trim()}\n\nReply with one JSON object that follows this JSON schema:\n${jsonEncode(schema)}';

  static String _fill(String text, Map<String, String> values) =>
      values.entries.fold(text, (t, e) => t.replaceAll('{${e.key}}', e.value));

  static String _fieldLines(List<FieldDef> fields) {
    final titles = {for (final s in Fields.sections) s.id: s.title};
    final out = StringBuffer();
    String? section;
    for (final f in fields) {
      if (f.section != section) out.writeln('\n# ${titles[section = f.section]}');
      out.writeln('${f.k} — ${f.label} — ${_kind(f)}${f.help == null ? '' : ' (${f.help})'}');
    }
    return out.toString().trim();
  }

  static String _kind(FieldDef f) => switch (f.type) {
        's' => '[${(f.opts ?? const []).join(' | ')}]',
        'n' => 'number',
        'd' => 'date',
        'ta' => 'long text',
        'l' => 'list of rows {${[
            for (final c in f.cols ?? const <FieldCol>[])
              '${c.k}: ${switch (c.type) { 's' => '[${(c.opts ?? const []).join(' | ')}]', 'n' => 'number', 'd' => 'date', _ => 'text' }}',
          ].join(', ')}} (put in "lists")',
        _ => 'text',
      };

  // ------------------------------------------------------------------ the form of the answer

  static const _text = {'type': 'string'};
  static const _cell = {
    'type': ['string', 'null'],
  };
  static const _yesNo = {'type': 'boolean'};
  static const _box = {
    'type': 'array',
    'items': {'type': 'integer'},
    'description': '[ymin, xmin, ymax, xmax] 0-1000',
  };
  static Map<String, Object?> _list(Object items) => {'type': 'array', 'items': items};
  static Map<String, Object?> _object(Map<String, Object?> properties, [List<String> required = const []]) =>
      {'type': 'object', 'properties': properties, if (required.isNotEmpty) 'required': required};

  static const hourKeys = ['hr', 'sbp', 'dbp', 'spo2', 'e', 'v', 'm', 'support', 'rbs', 'urine', 'drain'];
  static const _labKeys = ['ph', 'pco2', 'po2', 'hco3', 'be', 'lactate', 'na', 'k', 'hb', 'creatinine', 'urea', 'tlc', 'plt'];
  static const _fluidKeys = ['in_iv', 'in_oral', 'in_blood', 'out_urine', 'out_drain', 'out_other'];

  static Map<String, Object?> _pageSchema(List<FieldDef> fields, {required bool icu, required bool dated}) {
    final single = [for (final f in fields) if (f.type != 'l') f.k];
    final lists = [for (final f in fields) if (f.type == 'l') f];
    // Only an ICU table: it comes first and every cell has to be answered. Models otherwise leave it out, or give the
    // hours without their values (both seen in the lab).
    final onlyIcu = icu && single.isEmpty;
    return _object({
      if (dated) 'report_date': _text,
      if (icu) 'icu': _icuSchema(everyCell: onlyIcu),
      if (!onlyIcu)
        'fields': _list(_object(
          {'key': {..._text, 'enum': single}, 'value': _text, 'as_written': _text, 'box': _box, 'unsure': _yesNo},
          ['key', 'value', 'as_written'],
        )),
      if (lists.isNotEmpty)
        'lists': _list(_object({
          'key': {..._text, 'enum': [for (final f in lists) f.k]},
          'rows': _list(_object({
            for (final f in lists)
              for (final c in f.cols ?? const <FieldCol>[]) c.k: _text,
            'box': _box,
          })),
        }, ['key', 'rows'])),
      'unreadable': _list(_object({'what': _text, 'box': _box}, ['what'])),
      'notes': _text,
    }, [
      onlyIcu ? 'icu' : 'fields',
    ]);
  }

  static Map<String, Object?> _icuSchema({required bool everyCell}) {
    final unsure = _list(_text);
    return _object({
      'sheet_date': _text,
      'arrival': _text,
      'discharge': _text,
      'weight': _text,
      'strengths': _list(_object({'drug': _text, 'mg_per_50ml': _text}, ['drug', 'mg_per_50ml'])),
      'readings': _list(_object({
        't': _text,
        for (final k in hourKeys) k: everyCell ? _cell : _text,
        'drugs': _list(_object({'drug': _text, 'ml_h': _text}, ['drug', 'ml_h'])),
        'unsure': unsure,
        'box': _box,
      }, everyCell ? ['t', ...hourKeys, 'drugs'] : ['t'])),
      'events': _list(_object({'t': _text, 'type': _text, 'product': _text, 'units': _text, 'note': _text, 'box': _box}, ['t', 'type'])),
      'labs': _list(_object({'t': _text, for (final k in _labKeys) k: _text, 'unsure': unsure, 'box': _box}, ['t'])),
      'fluids': _list(_object({'date': _text, 'shift': _text, for (final k in _fluidKeys) k: _text, 'unsure': unsure, 'box': _box}, ['date', 'shift'])),
    }, everyCell ? ['sheet_date', 'readings'] : const []);
  }

  // ------------------------------------------------------------------ the second reader's short check of an ICU sheet

  /// The order of the numbers in each hour of the short answer.
  static const checkOrder = ['hr', 'sbp', 'dbp', 'spo2', 'e', 'v', 'm', 'urine', 'drain'];

  late final PageQuestion icuCheck = () {
    final layout = _icu.substring(_icu.indexOf('KNOWN LAYOUT'), _icu.indexOf('ICU RULES')).trim();
    final schema = _object({'date': _cell, 'hours': _list(_list(_cell)), 'drugs': _list(_list(_cell))}, ['hours']);
    return PageQuestion(
      _withForm(
          _fill(_check, {
            'WHAT': 'Give:\n'
                'This page is a handwritten ICU flow sheet. The values ARE written by hand in the grid: read them; use null only for a cell that is truly empty.\n'
                '$layout\n\n'
                '"date": the sheet date as written.\n'
                '"hours": one list per hour column that has values: ["HH:MM", HR, systolic, diastolic, SpO2, GCS E, GCS V, GCS M, urine mL, drain mL] '
                '(GCS rows: E 1-4, V 1-5 or "T", M 1-6; never the total). Use null for an empty cell.\n'
                '"drugs": one list per hour and infusion: ["HH:MM", drug name, mL/h].',
          }),
          schema),
      schema,
    );
  }();
}
