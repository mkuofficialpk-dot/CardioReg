// An AI's answer for one page, turned into values with their proof (the lab's contract: "cardioreg" and "evidence").
//
// Cleaning is done here, in code, so it is the same every time: units, dates, choices. A value that can't be placed is
// left out and said so; one that looks wrong is kept as read and marked red. Nothing is ever corrected silently.

import '../calc/scores.dart' show toNum;
import '../capture/model/capture_section.dart';
import '../capture/model/case_facts.dart';
import '../capture/model/read_job.dart';
import '../data/checks.dart';
import '../data/import_parser.dart';
import '../fields.dart';
import 'icu_packager.dart';
import 'reading_rules.dart';
import 'reply.dart';

class PagePackager {
  const PagePackager(this.rules);
  final ReadingRules rules;

  /// [by]: which AI and model read it. [second]: another AI's short check of an ICU sheet.
  PageAnswer pack(CaptureSection section, Map<String, Object?> reply, {String by = '', CaseDates dates = CaseDates.none, IcuSheet? second, String secondBy = ''}) {
    final page = _Page(this, by, _day(reply['report_date']));
    final allowed = {for (final f in rules.fieldsFor(section)) f.k};
    for (final item in mapsIn(reply['fields'])) {
      page.addField(item, allowed);
    }
    for (final list in mapsIn(reply['lists'])) {
      page.addList(list, allowed);
    }
    page.check();

    final raw = reply['icu'];
    final sheet = raw is Map && rules.typesOf(section).any((t) => t.icu)
        ? IcuPackager(rules).pack(raw.cast<String, Object?>(), page.problems, dates: dates)
        : null;
    if (sheet != null && second != null) sheet.compare(second, secondBy);

    final notes = '${reply['notes'] ?? ''}'.trim();
    return PageAnswer({
      'cardioreg': {
        ...page.values,
        if (sheet != null) '_icu': sheet.icu,
        '_uncertain': [for (final e in page.evidence.entries) if (e.value['status'] == 'red') e.key],
        if (notes.isNotEmpty) '_notes': notes,
      },
      'evidence': {
        'values': page.evidence,
        'icu_rows': sheet?.evidence ?? const [],
        'unreadable': [
          for (final u in mapsIn(reply['unreadable']))
            if ('${u['what'] ?? ''}'.trim().isNotEmpty) {'what': '${u['what']}'.trim(), 'page': 1, 'box': boxIn(u['box'])},
        ],
        'problems': page.problems,
        'warnings': const <String>[],
      },
    }, doubts: _doubts(section, page, sheet));
  }

  /// Why this answer deserves a second try with a stronger or another AI.
  List<String> _doubts(CaptureSection section, _Page page, IcuSheet? sheet) {
    final icuOnly = rules.fieldsFor(section).isEmpty;
    if (icuOnly) {
      if (sheet == null || !sheet.hasHours) return const ['no hourly values came back'];
      final red = sheet.rows.where((r) => r.isRed).length;
      return [if (sheet.rows.length >= 6 && red * 2 > sheet.rows.length) 'many hours look wrong'];
    }
    if (page.values.isEmpty && sheet == null) return const ['nothing was read on this page'];
    return [if (page.unsure >= 3 && page.unsure * 3 > page.values.length) 'the AI was unsure about many values'];
  }

  /// "10-Nov-2026 09:15 AM" is a day too.
  static String? _day(Object? raw) {
    final s = '${raw ?? ''}'.trim();
    if (s.isEmpty) return null;
    final words = s.split(RegExp(r'\s+'));
    return ImportParser.date(s) ?? ImportParser.date(words.first) ?? ImportParser.date(words.take(3).join(' '));
  }
}

/// One page while it is put together.
class _Page {
  _Page(this.packager, this.by, this.day);
  final PagePackager packager;
  final String by;
  final String? day;

  final values = <String, Object?>{};
  final evidence = <String, Map<String, Object?>>{};
  final problems = <String>[];
  int unsure = 0;

  void addField(Map<String, Object?> item, Set<String> allowed) {
    final key = '${item['key'] ?? ''}', raw = item['value'];
    if (raw == null || '$raw'.trim().isEmpty || packager.rules.isIdentity(key)) return;
    final f = Fields.byKey[key];
    if (f == null || !allowed.contains(key) || f.type == 'l') {
      if (f == null) problems.add('"$key" is not a CardioReg field, so it was left out.');
      return;
    }
    var value = ImportParser.value(f, raw, problems);
    if (value == null) return;
    final written = '${item['as_written'] ?? ''}'.trim();
    String? converted;
    final unit = packager.rules.units[key];
    if (unit != null && value is num && unit.applies(value)) {
      final now = double.parse((value * unit.factor).toStringAsFixed(6));
      converted = '$value ${unit.from} is ${_short(now)} ${unit.to}';
      value = _short(now);
    }
    final source = {
      'page': 1,
      'as_written': written.isEmpty ? null : written,
      'box': boxIn(item['box']),
      if (day != null) 'date': day,
      if (converted != null) 'converted': converted,
      if (by.isNotEmpty) 'model': by,
    };
    final reasons = [
      if (key == 'hb' && RegExp(r'%|\b(hct|pcv|haematocrit|hematocrit)\b', caseSensitive: false).hasMatch(written))
        'the page seems to say haematocrit (Hct, PCV), not haemoglobin',
      if (item['unsure'] == true) 'the reader was not sure',
      if (written.isEmpty) 'no proof from the page was given',
    ];
    if (item['unsure'] == true) unsure++;

    final before = evidence[key];
    if (before == null) {
      values[key] = value;
      evidence[key] = {'reasons': reasons, 'sources': [source], 'alternatives': <Object?>[]};
      return;
    }
    if ('${values[key]}' == '$value') return;
    // Twice on one page with different values: keep the first, show both.
    (before['alternatives'] as List).add({'value': value, 'page': 1});
    (before['reasons'] as List).add('the page also says $value');
  }

  void addList(Map<String, Object?> list, Set<String> allowed) {
    final f = Fields.byKey['${list['key']}'];
    if (f == null || f.type != 'l' || !allowed.contains(f.k)) return;
    final rows = ImportParser.value(f, mapsIn(list['rows']), problems);
    if (rows is! List) return;
    values[f.k] = [...(values[f.k] as List? ?? const []), ...rows];
    final boxes = [for (final r in mapsIn(list['rows'])) if (boxIn(r['box']) case final b?) b];
    evidence[f.k] = {
      'reasons': <String>[],
      'sources': [
        {
          'page': 1,
          'as_written': null,
          // Around all its rows.
          'box': boxes.isEmpty
              ? null
              : [
                  for (var i = 0; i < 4; i++) boxes.map((b) => b[i]).reduce((a, b) => i < 2 ? (a < b ? a : b) : (a > b ? a : b)),
                ],
          if (by.isNotEmpty) 'model': by,
        },
      ],
      'alternatives': <Object?>[],
    };
  }

  /// The app's own checks, on the values of this page together. Then every value gets its colour.
  void check() {
    final listed = values['graft_list'], grafts = toNum(values['grafts']);
    for (final e in evidence.entries) {
      final reasons = e.value['reasons'] as List;
      final warning = fieldWarning(e.key, values);
      if (warning != null) reasons.add(warning.replaceFirst(' — please check', ''));
      if (e.key == 'grafts' && listed is List && grafts != null && grafts != listed.length) {
        reasons.add('${listed.length} grafts are listed');
      }
      e.value['status'] = reasons.isEmpty ? 'amber' : 'red';
    }
  }

  static num _short(double v) => v == v.roundToDouble() ? v.toInt() : v;
}
