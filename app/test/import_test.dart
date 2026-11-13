import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:cardioreg/data/import_parser.dart';
import 'package:cardioreg/fields.dart';

void main() {
  setUpAll(() => Fields.loadFromString(File('assets/fields.json').readAsStringSync()));

  test('reads a normal Claude reply with code fences and text around it', () {
    final r = ImportParser.parse('''Here are the values:
```json
{"mrn": "MR-1", "name": "Test Patient", "age": "62", "sex": "male", "diabetes": "insulin",
 "creatinine": "1.4 mg/dL", "surgery_date": "11/11/2026", "hypertension": "yes",
 "graft_list": [{"conduit": "LIMA", "target": "LAD", "config": "single"}],
 "_uncertain": ["creatinine"], "_notes": "Page 3 unclear"}
```''');
    expect(r.values['age'], 62);
    expect(r.values['sex'], 'Male');
    expect(r.values['diabetes'], 'Insulin');
    expect(r.values['creatinine'], 1.4);
    expect(r.values['surgery_date'], '2026-11-11');
    expect(r.values['hypertension'], 'Yes');
    expect((r.values['graft_list'] as List).first, {'conduit': 'LIMA', 'target': 'LAD', 'config': 'Single'});
    expect(r.uncertain, {'creatinine'});
    expect(r.notes, 'Page 3 unclear');
    expect(r.problems, isEmpty);
  });

  test('labels are accepted as keys', () {
    final r = ImportParser.parse('{"MR / Hospital No.": "MR-2", "Age (years)": 50}');
    expect(r.values['mrn'], 'MR-2');
    expect(r.values['age'], 50);
  });

  test('unclear values are reported, not guessed', () {
    final r = ImportParser.parse('{"mrn": "MR-3", "sex": "unknown", "creatinine": "about 1", "surgery_date": "31/02/2026", "colour": "red"}');
    expect(r.values.containsKey('sex'), isFalse);
    expect(r.values.containsKey('creatinine'), isFalse);
    expect(r.values.containsKey('surgery_date'), isFalse);
    expect(r.problems.length, 4);
  });

  test('day-first dates', () {
    expect(ImportParser.date('05/03/2026'), '2026-03-05');
    expect(ImportParser.date('5-3-26'), '2026-03-05');
    expect(ImportParser.date('12 Nov 2026'), '2026-11-12');
  });

  test('calculated fields are ignored', () {
    final r = ImportParser.parse('{"mrn": "MR-4", "euroscore2": 99, "bmi": 50}');
    expect(r.values.keys, ['mrn']);
  });

  test('garbage is refused with a clear message', () {
    expect(() => ImportParser.parse('hello'), throwsA(isA<ImportError>()));
    expect(() => ImportParser.parse('{"mrn": '), throwsA(isA<ImportError>()));
  });

  test('instructions list every input field', () {
    final t = readerInstructions();
    expect(t.contains('creatinine — '), isTrue);
    expect(t.contains('euroscore2 — '), isFalse);
  });
}
