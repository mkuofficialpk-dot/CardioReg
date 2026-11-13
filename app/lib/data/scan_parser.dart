// Finds known values in text read from printed forms (on-device OCR). Pure Dart, unit-tested.
// Strict: a value is taken only when a known label and a clear value sit together. Ranges and
// conflicting values are reported, not guessed. Every value found is still checked by a person.
import '../fields.dart';
import 'import_parser.dart';

class _Rule {
  final String key;
  final RegExp label;
  final String kind; // n number, mr, sex
  const _Rule(this.key, this.label, [this.kind = 'n']);
}

/// Label at a word start; may be followed directly by a number ("EF35%") but not by more letters.
RegExp _r(String p) => RegExp('\\b(?:$p)(?![A-Za-z])', caseSensitive: false);

final _rules = <_Rule>[
  _Rule('mrn', _r(r'MR\s*No|MRN|M\.R\.?\s*No|Hospital\s*No|Reg(?:istration)?\s*No|CR\s*No'), 'mr'),
  _Rule('age', _r(r'Age')),
  _Rule('sex', _r(r'Sex|Gender'), 'sex'),
  _Rule('height_cm', _r(r'Height|Ht')),
  _Rule('weight_kg', _r(r'Weight|Wt')),
  _Rule('hba1c', _r(r'Hb\s*A1c')),
  _Rule('hb', _r(r'Hb(?!\s*A1c)|Ha?emoglobin')),
  _Rule('creatinine', _r(r'(?:S(?:erum)?\.?\s*)?Creat(?:inine)?(?!\s*clearance)')),
  _Rule('tlc', _r(r'TLC|WBC|Total\s+Leu[ck]ocyte\s+Count')),
  _Rule('platelets', _r(r'Platelets?(?:\s*Count)?')),
  _Rule('albumin', _r(r'(?:S(?:erum)?\.?\s*)?Albumin')),
  _Rule('bilirubin', _r(r'(?:Total\s+)?Bilirubin(?:\s*Total)?')),
  _Rule('inr_preop', _r(r'INR')),
  _Rule('tsh', _r(r'TSH')),
  _Rule('ntprobnp', _r(r'NT\s*-?\s*pro\s*-?\s*BNP')),
  _Rule('lvef', _r(r'LVEF|L\.?V\.?\s*E\.?F|Ejection\s+Fraction|EF')),
  _Rule('lvedd', _r(r'LVEDD|LVIDd|LVID\s*\(?d\)?')),
  _Rule('lvesd', _r(r'LVESD|LVIDs|LVID\s*\(?s\)?')),
  _Rule('la_size', _r(r'(?:LA(?:\s*(?:size|diameter|dimension))?|Left\s+Atri(?:um|al)(?:\s+size)?)(?!\s*(?:thrombus|clot))')),
  _Rule('tapse', _r(r'TAPSE')),
  _Rule('pasp', _r(r'PASP|RVSP|PA\s*(?:systolic\s*)?pressure')),
  _Rule('mva', _r(r'MVA')),
  _Rule('ava', _r(r'AVA')),
  _Rule('cpb_time', _r(r'CPB(?:\s*time)?|Bypass\s+time|Pump\s+time')),
  _Rule('xclamp_time', _r(r'Cross[\s-]*clamp(?:\s*time)?|X[\s-]*clamp(?:\s*time)?|ACC(?:\s*time)?|Aortic\s+cross[\s-]*clamp')),
];

class ScanFinding {
  final String key;
  final Object value;
  final String source; // the line it came from
  final int page;
  ScanFinding(this.key, this.value, this.source, this.page);
}

class ScanParser {

  /// [pages] = recognised lines, one list per page. Returns values plus where each was found.
  static (ImportResult, Map<String, String>) parse(List<List<String>> pages) {
    final found = <String, List<ScanFinding>>{};
    final problems = <String>[];
    for (var p = 0; p < pages.length; p++) {
      final lines = pages[p];
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        for (final rule in _rules) {
          final m = rule.label.firstMatch(line);
          if (m == null) continue;
          var rest = line.substring(m.end);
          var src = line.trim();
          // Value often sits on the next line in two-column reports.
          if (_valueIn(rule, rest) == null && i + 1 < lines.length) {
            rest = lines[i + 1];
            src = '${line.trim()} / ${lines[i + 1].trim()}';
          }
          final v = _valueIn(rule, rest);
          if (v == null) continue;
          if (v == 'range') {
            problems.add('${_label(rule.key)} is written as a range ("${src.trim()}", page ${p + 1}) — enter it yourself.');
            continue;
          }
          (found[rule.key] ??= []).add(ScanFinding(rule.key, v, src, p + 1));
        }
      }
    }
    final values = <String, Object?>{};
    final sources = <String, String>{};
    for (final e in found.entries) {
      final distinct = e.value.map((f) => '${f.value}').toSet();
      if (distinct.length > 1) {
        problems.add('${_label(e.key)}: different values found (${distinct.join(', ')}) — enter the right one yourself.');
        continue;
      }
      values[e.key] = e.value.first.value;
      sources[e.key] = '“${e.value.first.source}” · page ${e.value.first.page}';
    }
    // Every scanned value is checked anyway; "unsure" tags are kept for Claude's own doubts.
    return (ImportResult(values, problems, <String>{}, null), sources);
  }

  static String _label(String k) => Fields.byKey[k]?.label ?? k;

  static Object? _valueIn(_Rule rule, String rest) {
    switch (rule.kind) {
      case 'mr':
        final m = RegExp(r'^[\s:.#\-]*([A-Za-z]{0,4}[-/]?\d[\w/-]{2,})').firstMatch(rest);
        return m?.group(1)?.toUpperCase();
      case 'sex':
        final m = RegExp(r'^[\s:.\-]*(Male|Female|M|F)\b', caseSensitive: false).firstMatch(rest);
        if (m == null) return null;
        return m.group(1)!.toLowerCase().startsWith('f') ? 'Female' : 'Male';
      default:
        return _number(rest);
    }
  }

  static final _lead = RegExp(r'^[\s:=\-–.]*');
  static final _numAt = RegExp(r'^(\d+(?:\.\d+)?)(\s*[-–]\s*\d+(?:\.\d+)?)?');
  static final _word = RegExp(r'^[A-Za-z()%/µ]{1,12}');

  /// First number after the label, allowing up to two short words in between ("LA size (mm): 44",
  /// a misread "slze"), and skipping unit tokens like "x10^9/L". Ranges are reported, not guessed.
  static Object? _number(String rest) {
    var s = rest;
    for (var step = 0; step < 4; step++) {
      s = s.replaceFirst(_lead, '');
      final m = _numAt.firstMatch(s);
      if (m != null) {
        if (s.substring(m.end).startsWith('^')) {
          s = s.replaceFirst(RegExp(r'^\S*'), ''); // unit like 10^9/L
          continue;
        }
        if (m.group(2) != null) return 'range';
        return ImportParser.number(m.group(1));
      }
      final w = _word.firstMatch(s);
      if (w == null) return null;
      s = s.substring(w.end);
    }
    return null;
  }
}
