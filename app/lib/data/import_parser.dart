// Turns what Claude/ChatGPT returns into clean CardioReg values. Tolerant of small differences, strict about meaning:
// anything it cannot place exactly is reported, never guessed.
import 'dart:convert';

import '../calc/scores.dart' show toNum;
import '../fields.dart';
import 'icu.dart' show normalizeIcu, icuReaderInstructions;

class ImportResult {
  final Map<String, Object?> values;
  final List<String> problems; // shown to the user
  final Set<String> uncertain; // keys Claude itself marked as unsure
  final String? notes;
  final Map<String, Object?>? icu; // flow-sheet rows, merged into the ICU stay
  ImportResult(this.values, this.problems, this.uncertain, this.notes, {this.icu});
}

class ImportError implements Exception {
  final String message;
  ImportError(this.message);
  @override
  String toString() => message;
}

class ImportParser {
  /// Pulls the JSON object out of a reply that may have text or ``` fences around it.
  static Map<String, Object?> extractJson(String text) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw ImportError('No CardioReg data found. Copy the whole reply from Claude, including { and }.');
    }
    Object? j;
    try {
      j = jsonDecode(text.substring(start, end + 1));
    } on FormatException {
      throw ImportError('The copied data is incomplete or damaged. Ask Claude to send it again, then copy all of it.');
    }
    if (j is! Map) throw ImportError('No CardioReg data found.');
    return j.cast<String, Object?>();
  }

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static Map<String, FieldDef>? _byLoose;
  static FieldDef? _field(String key) {
    final f = Fields.byKey[key];
    if (f != null) return f;
    _byLoose ??= {
      for (final d in Fields.byKey.values) ...{_norm(d.k): d, _norm(d.label): d},
    };
    return _byLoose![_norm(key)];
  }

  static const _yes = {'yes', 'y', 'true', 'present', 'positive', '+', 'haan'};
  static const _no = {'no', 'n', 'false', 'absent', 'negative', 'nil', 'none', '-', 'nahi'};

  /// Matches a choice to the field's allowed options. Returns null when it cannot be matched safely.
  static String? choice(List<String> opts, Object? raw) {
    final v = raw.toString().trim();
    if (opts.contains(v)) return v;
    final low = v.toLowerCase();
    for (final o in opts) {
      if (o.toLowerCase() == low) return o;
    }
    final n = _norm(v);
    for (final o in opts) {
      if (_norm(o) == n) return o;
    }
    if (opts.contains('Yes') && _yes.contains(low)) return 'Yes';
    if (opts.contains('No') && _no.contains(low)) return 'No';
    // A unique option that starts the same way ("Mod" → "Moderate (31-50%)").
    final starts = opts.where((o) => n.isNotEmpty && _norm(o).startsWith(n)).toList();
    if (starts.length == 1) return starts.first;
    return null;
  }

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  /// Dates as written in Pakistan (day first): 12/11/2026, 12-11-26, 12 Nov 2026, 2026-11-12.
  static String? date(Object? raw) {
    final v = raw.toString().trim();
    String iso(int y, int m, int d) {
      if (y < 100) y += 2000;
      return '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
    }

    bool ok(int y, int m, int d) {
      if (y < 100) y += 2000;
      if (m < 1 || m > 12 || d < 1 || d > 31 || y < 1950 || y > 2100) return false;
      final dt = DateTime(y, m, d);
      return dt.month == m && dt.day == d;
    }

    var m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(v);
    if (m != null) {
      final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
      return ok(y, mo, d) ? iso(y, mo, d) : null;
    }
    m = RegExp(r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})$').firstMatch(v);
    if (m != null) {
      final d = int.parse(m[1]!), mo = int.parse(m[2]!), y = int.parse(m[3]!);
      return ok(y, mo, d) ? iso(y, mo, d) : null;
    }
    m = RegExp(r'^(\d{1,2})[\s\-]+([A-Za-z]{3})[A-Za-z]*[\s\-,]+(\d{2,4})$').firstMatch(v);
    if (m != null) {
      final d = int.parse(m[1]!), mo = _months[m[2]!.toLowerCase()], y = int.parse(m[3]!);
      return mo != null && ok(y, mo, d) ? iso(y, mo, d) : null;
    }
    return null;
  }

  /// "1.4 mg/dL" → 1.4 ; "62" → 62 ; "≈60" → null (unclear values are not guessed).
  static Object? number(Object? raw) {
    if (raw is int) return raw;
    if (raw is double) return raw == raw.roundToDouble() ? raw.toInt() : raw;
    var v = raw.toString().trim();
    // "25,400" is twenty-five thousand four hundred.
    if (RegExp(r'^\d{1,3}(,\d{3})+(\.\d+)?(?!\d)').hasMatch(v)) v = v.replaceAllMapped(RegExp(r'(\d),(?=\d{3})'), (m) => m[1]!);
    final m = RegExp(r'^-?\d+(\.\d+)?').firstMatch(v);
    if (m == null) return null;
    final rest = v.substring(m.end).trim();
    if (rest.isNotEmpty && !RegExp(r'^[a-zA-Z%/°µ²³.\s\d]*$').hasMatch(rest)) return null;
    final n = toNum(m[0])!;
    return m[1] == null ? n.toInt() : n;
  }

  static ImportResult parse(String text) {
    final j = extractJson(text);
    final values = <String, Object?>{};
    final problems = <String>[];
    final uncertain = <String>{};
    String? notes;
    Map<String, Object?>? icu;

    for (final e in j.entries) {
      final key = e.key;
      final raw = e.value;
      if (key == '_uncertain') {
        if (raw is List) {
          for (final k in raw) {
            final f = _field(k.toString());
            if (f != null) uncertain.add(f.k);
          }
        }
        continue;
      }
      if (key == '_icu' || key == 'icu') {
        icu = normalizeIcu(raw, problems);
        continue;
      }
      if (key == '_notes' || key == 'notes') {
        if (raw != null && raw.toString().trim().isNotEmpty) notes = raw.toString().trim();
        continue;
      }
      if (raw == null || (raw is String && raw.trim().isEmpty) || (raw is List && raw.isEmpty)) continue;
      final f = _field(key);
      if (f == null) {
        problems.add('"$key" is not a CardioReg field — left out ($raw).');
        continue;
      }
      if (f.isCalc) continue; // the app calculates these itself
      final v = _value(f.label, f.type, f.opts, f.cols, raw, problems);
      if (v != null) values[f.k] = v;
    }
    if (values.isEmpty && icu == null) throw ImportError('No usable values were found in the copied text.');
    return ImportResult(values, problems, uncertain, notes, icu: icu);
  }

  /// One value cleaned for its field, or null with the reason added to [problems].
  static Object? value(FieldDef f, Object raw, List<String> problems) => _value(f.label, f.type, f.opts, f.cols, raw, problems);

  static Object? _value(String label, String type, List<String>? opts, List<FieldCol>? cols, Object raw, List<String> problems) {
    switch (type) {
      case 's':
        final c = choice(opts ?? const [], raw);
        if (c == null) problems.add('$label: "$raw" is not one of the allowed answers (${(opts ?? []).join(', ')}) — left out.');
        return c;
      case 'n':
        final n = number(raw);
        if (n == null) problems.add('$label: "$raw" is not a clear number — left out.');
        return n;
      case 'd':
        final d = date(raw);
        if (d == null) problems.add('$label: "$raw" is not a clear date — left out.');
        return d;
      case 'l':
        if (raw is! List) {
          problems.add('$label: expected a list — left out.');
          return null;
        }
        final rows = <Map<String, Object?>>[];
        for (final r in raw) {
          if (r is! Map) continue;
          final row = <String, Object?>{};
          for (final c in cols ?? const <FieldCol>[]) {
            final cv = r[c.k] ?? r[c.label];
            if (cv == null || cv.toString().trim().isEmpty) continue;
            final v = _value('$label · ${c.label}', c.type, c.opts, null, cv, problems);
            if (v != null) row[c.k] = v;
          }
          if (row.isNotEmpty) rows.add(row);
        }
        return rows.isEmpty ? null : rows;
      default:
        final s = raw.toString().trim();
        return s.isEmpty ? null : s;
    }
  }
}

/// The instructions pasted once into a Claude (or ChatGPT) project. Built from the live field list.
String readerInstructions() {
  final b = StringBuffer()
    ..writeln('You are CardioReg Reader. You read photos of a cardiac surgery patient file (handwritten or printed) and return the values for the CardioReg registry app.')
    ..writeln()
    ..writeln('RULES')
    ..writeln('1. Reply with ONE JSON object only, inside a ```json code block. No other text.')
    ..writeln('2. Use only the keys listed below. Leave out any key whose value is not written in the file. Never guess or calculate.')
    ..writeln('3. Choice fields: use exactly one of the allowed answers shown in [ ].')
    ..writeln('4. Numbers: digits only, no units (e.g. "creatinine": 1.4). Dates: YYYY-MM-DD.')
    ..writeln('5. If you can read a value but are not sure, still include it and add its key to "_uncertain": [...].')
    ..writeln('6. Put anything important that has no key (or that you could not read) in "_notes".')
    ..writeln('7. Always include "mrn" if any MR / hospital number is visible.')
    ..writeln()
    ..writeln('KEYS');
  for (final s in Fields.sections) {
    if (s.fields.every((f) => f.isCalc)) continue; // e.g. ICU results: worked out by the app
    b.writeln();
    b.writeln('# ${s.title}');
    for (final f in s.fields) {
      if (f.isCalc) continue;
      final kind = switch (f.type) {
        's' => '[${(f.opts ?? []).join(' | ')}]',
        'n' => 'number',
        'd' => 'date',
        'l' => 'list of {${(f.cols ?? []).map((c) => c.type == 's' ? '${c.k}: [${(c.opts ?? []).join(' | ')}]' : '${c.k}: ${c.type == 'n' ? 'number' : c.type == 'd' ? 'date' : 'text'}').join(', ')}}',
        _ => 'text',
      };
      b.writeln('${f.k} — ${f.label} — $kind');
    }
  }
  b
    ..writeln()
    ..write(icuReaderInstructions())
    ..writeln()
    ..writeln('EXAMPLE')
    ..writeln('```json')
    ..writeln('{"mrn": "MR-240871", "name": "…", "age": 62, "sex": "Male", "diabetes": "Oral", "creatinine": 1.1,')
    ..writeln(' "graft_list": [{"conduit": "LIMA", "target": "LAD", "config": "Single"}],')
    ..writeln(' "_uncertain": ["creatinine"], "_notes": "Page 3 partly unreadable."}')
    ..writeln('```');
  return b.toString();
}
