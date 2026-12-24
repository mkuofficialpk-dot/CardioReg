import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:cardioreg/data/checks.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/fields.dart';

void main() {
  setUpAll(() => Fields.loadFromString(File('assets/fields.json').readAsStringSync()));

  test('unusual values and impossible combinations are flagged', () {
    expect(fieldWarning('weight_kg', {'weight_kg': 162}), isNull); // within 2–200
    expect(fieldWarning('weight_kg', {'weight_kg': 260}), isNotNull);
    expect(fieldWarning('xclamp_time', {'xclamp_time': 210, 'cpb_time': 140}), contains('longer than bypass'));
    expect(fieldWarning('discharge_date', {'discharge_date': '2026-01-01', 'surgery_date': '2026-01-05'}), isNotNull);
  });

  test('record issues list missing key fields and unchecked values', () {
    final r = CaseRecord('a', {'age': 60, 'creatinine': 40}, {'age'}, '2026-01-01', '2026-01-01', null, null);
    final issues = recordIssues(r);
    expect(issues.where((i) => i.kind == 'odd').length, 1);
    expect(issues.where((i) => i.kind == 'unchecked').length, 1);
    expect(issues.where((i) => i.kind == 'missing').any((i) => i.key == 'sex'), isTrue);
  });
}
