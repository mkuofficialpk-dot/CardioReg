// Finds what must be covered on a page before it may leave the tablet: the patient's name, the father's or
// husband's name, MR number, phone, CNIC and address. Pure rules over the recognised words, tested with examples.
//
// Three ways, all used on every page:
//  - a printed label ("Name:", "MR No", "S/O"): everything beside it, up to the next label or the edge of the page.
//    This also covers handwriting that the recogniser can't read;
//  - what the record already knows (its name, MR number and phone), wherever it is written;
//  - the shape of a CNIC or phone number.
//
// Covering too much is fine, too little is not. [PageCover.nameFound] is true only when a name's place was found.

import '../model/case_facts.dart';
import '../model/page_cover.dart';
import '../model/page_text.dart';

class IdentityFinder {
  const IdentityFinder._();

  static PageCover find(PageText text, CaseFacts facts) {
    final boxes = <CoverBox>[];
    var nameFound = false;
    for (final row in text.rows) {
      for (var i = 0; i < row.length; i++) {
        final label = _labelAt(row, i);
        if (label == null) continue;
        final (kind, last) = label;
        final box = _beside(row, last, kind);
        boxes.add(box);
        // A narrow gap is a table heading, with the name written somewhere below it.
        if (kind == _Kind.name && box.width >= _enoughForName) nameFound = true;
        i = last;
      }
      boxes.addAll(_numbers(row));
    }
    final known = _known(text.words, facts);
    boxes.addAll(known.boxes);
    return PageCover(_joined(boxes), nameFound: nameFound || known.name);
  }

  static const _enoughForName = 100.0;

  // ------------------------------------------------------------------ labels

  static String _plain(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  static int _digits(String s) => RegExp(r'\d').allMatches(s).length;

  /// "Test name", "Name of surgeon": not the patient's.
  static const _otherNames = {
    'test', 'tests', 'drug', 'medicine', 'brand', 'generic', 'product', 'hospital', 'doctor', 'dr', 'consultant', 'surgeon',
    'procedure', 'operation', 'investigation', 'ward', 'unit', 'nurse', 'staff', 'assistant', 'anaesthetist', 'anesthetist',
    'perfusionist', 'file', 'physician', 'cardiologist', //
  };
  static const _guardian = {'so', 'do', 'wo', 'co'};
  static const _guardianWords = {'father', 'fathers', 'husband', 'husbands', 'guardian', 'guardians', 'fathername', 'husbandname'};
  static const _phone = {'phone', 'ph', 'tel', 'telephone', 'mobile', 'mob', 'cell', 'contact', 'phoneno', 'mobileno', 'contactno', 'cellno', 'phno', 'telno', 'whatsapp'};
  static const _cnic = {'cnic', 'nic', 'cnicno', 'nicno', 'idcard'};
  static const _record = {'mrn', 'mrno', 'mrnumber', 'mrnno', 'regno', 'hospitalno', 'patientid', 'uhid', 'pid', 'admno', 'registrationno'};
  static const _recordFirst = {'mr', 'reg', 'registration', 'hospital', 'admission', 'adm', 'patient', 'medical'};
  static const _number = {'no', 'num', 'number', 'id', 'record'};
  static const _titles = {'mr', 'mrs', 'ms', 'miss', 'mst', 'master'};

  /// After "MR", which on an echo report is mitral regurgitation.
  static const _grades = {
    'mild', 'moderate', 'severe', 'trivial', 'trace', 'none', 'nil', 'grade', 'jet', 'present', 'absent', 'and', 'with', 'is', 'was',
    'no', 'eccentric', 'central', 'vena', 'eroa', 'gradient', //
  };

  /// Where a covered part ends: labels a form prints after the name on the same line.
  static const _stops = {
    'age', 'sex', 'gender', 'date', 'dated', 'dob', 'bed', 'ward', 'weight', 'wt', 'height', 'ht', 'bsa', 'bmi', 'diagnosis', 'dx',
    'time', 'consultant', 'surgeon', 'procedure', 'operation', 'bloodgroup', 'specimen', 'sample', 'reported', 'collected', 'collection',
    'registered', 'referred', 'doa', 'dos', 'dod', 'doo', //
  };

  /// What label starts at word [i], and its last word.
  static (_Kind, int)? _labelAt(List<PageWord> row, int i) {
    String at(int k) => k < row.length ? _plain(row[k].text) : '';
    final raw = row[i].text;
    final w = at(i), next = at(i + 1);

    // "Name:Ali" is one word for the recogniser: the label's own word is covered from the start (see [_beside]).
    final glued = RegExp(r'^(name|patient|mrn|mr\s?no|cnic|phone|mobile|contact|address)[.#]?[:\-]\S', caseSensitive: false).firstMatch(raw)?[1];
    if (glued != null) return (const {'name', 'patient'}.contains(glued.toLowerCase()) ? _Kind.name : _Kind.number, i);

    if (const {'patient', 'patients', 'pt', 'pts'}.contains(w) && (next == 'name' || next == 'names')) return (_Kind.name, i + 1);
    if (w == 'name' && next == 'of') {
      return const {'patient', 'pt', 'the'}.contains(at(i + 2)) ? (_Kind.name, i + (at(i + 2) == 'the' ? 3 : 2).clamp(0, row.length - 1 - i)) : null;
    }
    if (w == 'name' || w == 'patientname' || w == 'ptname') {
      return i > 0 && _otherNames.contains(at(i - 1)) ? null : (_Kind.name, i);
    }
    // "Patient: Ali Khan", with or without the word name.
    if (const {'patient', 'pt'}.contains(w) && (raw.endsWith(':') || (i + 1 < row.length && row[i + 1].text.startsWith(':')))) return (_Kind.name, i);
    if (_guardianWords.contains(w)) return (_Kind.name2, next == 'name' ? i + 1 : i);
    if (_guardian.contains(w) && RegExp(r'^[sdwc]\s?[/|\\]\s?[o0]', caseSensitive: false).hasMatch(raw)) return (_Kind.name2, i);
    if (const {'s', 'd', 'w', 'c'}.contains(w) && raw.contains('/') && next == 'o') return (_Kind.name2, i + 1);
    if (w == 'address' || w == 'addr') return (_Kind.number, i);
    if (_phone.contains(w) || _cnic.contains(w) || _record.contains(w)) return (_Kind.number, _number.contains(next) ? i + 1 : i);
    if (w == 'id' && next == 'card') return (_Kind.number, i + 1);
    if (_recordFirst.contains(w) && _number.contains(next) && !(w == 'mr' && next == 'no' && _grades.contains(at(i + 2)))) {
      return (_Kind.number, _number.contains(at(i + 2)) ? i + 2 : i + 1);
    }
    if (w == 'mr' && (raw.contains('#') || (i + 1 < row.length && (row[i + 1].text.startsWith('#') || _digits(next) >= 4)))) {
      return (_Kind.number, i);
    }
    if (_titles.contains(w) && next.length >= 3 && _digits(next) == 0 && !_grades.contains(next) && RegExp('^[A-Z]').hasMatch(row[i + 1].text)) {
      return (_Kind.title, i);
    }
    return null;
  }

  /// Everything beside the label that ends at word [label].
  static CoverBox _beside(List<PageWord> row, int label, _Kind kind) {
    final l = row[label];
    final glued = RegExp(r'[:\-]\S').hasMatch(l.text);
    var end = 1000.0;
    for (var k = label + 1; k < row.length; k++) {
      final w = row[k];
      if (w.left < l.right - 1) continue;
      final stop = _stops.contains(_plain(w.text)) || _labelAt(row, k) != null;
      if (stop && k > label) {
        end = w.left - 3;
        break;
      }
      if (kind == _Kind.title && k == label + 4) {
        end = w.left - 3; // "Mr. Ali Khan" in a sentence: the rest of the line is not a name
        break;
      }
    }
    // Handwriting is taller than the printed label and sits above its line.
    return CoverBox.between(glued ? l.left : l.right + 2, l.top - .9 * l.height, end < l.right ? l.right + 2 : end, l.bottom + .6 * l.height);
  }

  // ------------------------------------------------------------------ numbers by their shape

  static final _shapes = [
    RegExp(r'\d{5}\s*-?\s*\d{7}\s*-?\s*\d(?!\d)'), // CNIC
    RegExp(r'(?:\+?\s*92|0)\s*-?\s*3\d{2}\s*-?\s*\d{3}\s*-?\s*\d{4}(?!\d)'), // mobile
    RegExp(r'(?<!\d)0\d{2,4}\s*-\s*\d{6,8}(?!\d)'), // landline
  ];

  static List<CoverBox> _numbers(List<PageWord> row) {
    final line = StringBuffer();
    final at = <(int, int)>[];
    for (final w in row) {
      if (line.isNotEmpty) line.write(' ');
      at.add((line.length, line.length + w.text.length));
      line.write(w.text);
    }
    return [
      for (final shape in _shapes)
        for (final m in shape.allMatches('$line'))
          for (final (i, (from, to)) in at.indexed)
            if (from < m.end && to > m.start) _around(row[i]),
    ];
  }

  static CoverBox _around(PageWord w) =>
      CoverBox.between(w.left - 4, w.top - .25 * w.height, w.right + 4, w.bottom + .25 * w.height);

  // ------------------------------------------------------------------ what the record knows

  static ({List<CoverBox> boxes, bool name}) _known(List<PageWord> words, CaseFacts facts) {
    final boxes = <CoverBox>[];
    final names = [
      for (final n in facts.names) {for (final t in n.split(RegExp(r'[^A-Za-z]+'))) if (t.length >= 3) t.toLowerCase()},
    ];
    final numbers = [for (final n in facts.numbers) _plain(n)].where((n) => n.length >= 4);
    final found = <String>{};
    for (final w in words) {
      for (final part in w.text.toLowerCase().split(RegExp('[^a-z]+'))) {
        for (final t in names.expand((n) => n)) {
          if (_alike(part, t)) {
            found.add(t);
            boxes.add(_around(w));
          }
        }
      }
      final p = _plain(w.text);
      if (numbers.any((n) => p.contains(n) || (_digits(p) >= 4 && _digits(p) == p.length && n.endsWith(p)))) boxes.add(_around(w));
    }
    // The whole name, not just one part of it: the surgeon may be a Muhammad too.
    final own = facts.names.isEmpty ? const <String>{} : names.first;
    return (boxes: boxes, name: own.length > 1 && found.containsAll(own));
  }

  /// Equal, or one letter different in a longer word (the recogniser's usual mistake).
  static bool _alike(String a, String b) {
    if (a == b) return true;
    if (a.length < 5 || b.length < 5 || (a.length - b.length).abs() > 1) return false;
    var i = 0;
    while (i < a.length && i < b.length && a[i] == b[i]) {
      i++;
    }
    return a.substring(a.length > b.length ? i + 1 : i + (a.length == b.length ? 1 : 0)) ==
        b.substring(b.length > a.length ? i + 1 : i + (a.length == b.length ? 1 : 0));
  }

  // ------------------------------------------------------------------

  /// Boxes that overlap on the same line become one, so the page shows a few clear covers.
  static List<CoverBox> _joined(List<CoverBox> boxes) {
    final out = <CoverBox>[];
    for (final b in [...boxes.where((b) => b.width > 0 && b.height > 0)]..sort((a, b) => a.left.compareTo(b.left))) {
      final i = out.indexWhere((o) {
        final shared = (o.bottom < b.bottom ? o.bottom : b.bottom) - (o.top > b.top ? o.top : b.top);
        return shared > .6 * (o.height < b.height ? o.height : b.height) && b.left <= o.right + 6;
      });
      if (i < 0) {
        out.add(b);
      } else {
        final o = out[i];
        out[i] = CoverBox(o.left, o.top < b.top ? o.top : b.top, o.right > b.right ? o.right : b.right, o.bottom > b.bottom ? o.bottom : b.bottom);
      }
    }
    return out..sort((a, b) => a.top.compareTo(b.top));
  }
}

/// name2: the father's or husband's; it does not prove that the patient's own name was found.
enum _Kind { name, name2, number, title }
