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

RegExp _r(String p) => RegExp(p, caseSensitive: false);

final _rules = <_Rule>[
  _Rule('mrn', _r(r'\b(MR\s*No|MRN|M\.R\.?\s*No|Hospital\s*No|Reg(istration)?\s*No|CR\s*No)\b\.?'), 'mr'),
  _Rule('age', _r(r'\bAge\b')),
  _Rule('sex', _r(r'\b(Sex|Gender)\b'), 'sex'),
  _Rule('height_cm', _r(r'\bHeight\b')),
  _Rule('weight_kg', _r(r'\bWeight\b')),
  _Rule('hba1c', _r(r'\bHb\s*A1c\b')),
  _Rule('hb', _r(r'\b(Hb|Ha?emoglobin)\b(?!\s*A1c)')),
  _Rule('creatinine', _r(r'\b(S(erum)?\.?\s*)?Creat(inine)?\b(?!\s*clearance)')),
  _Rule('tlc', _r(r'\b(TLC|WBC|Total\s+Leu[ck]ocyte\s+Count)\b')),
  _Rule('platelets', _r(r'\bPlatelets?(\s*Count)?\b')),
  _Rule('albumin', _r(r'\b(S(erum)?\.?\s*)?Albumin\b')),
  _Rule('bilirubin', _r(r'\b(Total\s+)?Bilirubin(\s*Total)?\b')),
  _Rule('inr_preop', _r(r'\bINR\b')),
  _Rule('tsh', _r(r'\bTSH\b')),
  _Rule('ntprobnp', _r(r'\bNT\s*-?\s*pro\s*-?\s*BNP\b')),
  _Rule('lvef', _r(r'\b(LVEF|L\.?V\.?\s*E\.?F|Ejection\s+Fraction|EF)\b')),
  _Rule('lvedd', _r(r'\b(LVEDD|LVIDd|LVID\s*\(?d\)?)\b')),
  _Rule('lvesd', _r(r'\b(LVESD|LVIDs|LVID\s*\(?s\)?)\b')),
  _Rule('la_size', _r(r'\b(LA\s*(size|diameter)?|Left\s+Atrium)\b(?!\s*thrombus)')),
  _Rule('tapse', _r(r'\bTAPSE\b')),
  _Rule('pasp', _r(r'\b(PASP|RVSP|PA\s*(systolic\s*)?pressure)\b')),
  _Rule('mva', _r(r'\bMVA\b')),
  _Rule('ava', _r(r'\bAVA\b')),
  _Rule('cpb_time', _r(r'\b(CPB(\s*time)?|Bypass\s+time|Pump\s+time)\b')),
  _Rule('xclamp_time', _r(r'\b(Cross[\s-]*clamp(\s*time)?|X[\s-]*clamp|ACC(\s*time)?|Aortic\s+cross[\s-]*clamp)\b')),
];

class ScanFinding {
  final String key;
  final Object value;
  final String source; // the line it came from
  final int page;
  ScanFinding(this.key, this.value, this.source, this.page);
}

class ScanParser {
  static final _num = RegExp(r'^[\s:=\-–.]*(-?\d+(?:\.\d+)?)(\s*[-–]\s*\d+(?:\.\d+)?)?');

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
    return (ImportResult(values, problems, values.keys.toSet(), null), sources);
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
        final m = _num.firstMatch(rest);
        if (m == null) return null;
        if (m.group(2) != null) return 'range';
        return ImportParser.number(m.group(1));
    }
  }
}
