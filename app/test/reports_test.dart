import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:cardioreg/data/reports.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/fields.dart';

CaseRecord rec(String id, Map<String, Object?> d, {String created = '2026-11-01T00:00:00Z'}) =>
    CaseRecord(id, d, {}, created, created, 'Dr. Test', 'Dr. Test');

void main() {
  setUpAll(() => Fields.loadFromString(File('assets/fields.json').readAsStringSync()));

  group('follow-up schedule', () {
    final base = {'discharge_status': 'Alive', 'surgery_date': '2026-01-01'};
    test('first review is at 30 days', () {
      final f = nextFollowup(base)!;
      expect(f.label, '30-day review');
      expect(f.due, DateTime(2026, 1, 31));
    });
    test('a visit near the 30-day date moves it to 6 months', () {
      expect(nextFollowup({...base, 'last_followup': '2026-01-25'})!.label, '6-month review');
    });
    test('no follow-up for deaths or patients not yet discharged', () {
      expect(nextFollowup({...base, 'late_death': 'Yes'}), isNull);
      expect(nextFollowup({'surgery_date': '2026-01-01'}), isNull);
    });
  });

  test('case log hides names and MR when asked', () {
    final rs = [rec('a', {'mrn': 'MR-1', 'name': 'Secret Name', 'age': 60})];
    final t = caseLog(rs, hideNames: true);
    expect(t.headers.first, 'Case');
    expect(t.rows.first.first, 'C-0001');
    expect(t.rows.first.contains('Secret Name'), isFalse);
    expect(t.rows.first.contains('MR-1'), isFalse);
  });

  test('full dataset drops identifiers and keeps a dictionary', () {
    final (data, dict) = fullDataset([rec('a', {'name': 'Secret', 'age': 60})], hideNames: true);
    expect(data.headers.contains('name'), isFalse);
    expect(data.headers.contains('age'), isTrue);
    expect(dict.rows.any((r) => r.first == 'age'), isTrue);
  });

  test('CSV quotes commas and quotes', () {
    final csv = toCsv(const Table2('x', ['a', 'b'], [
      ['1, 2', 'say "hi"'],
    ]));
    expect(csv.contains('"1, 2","say ""hi"""'), isTrue);
  });

  test('codes follow entry order', () {
    final c = caseCodes([
      rec('late', {}, created: '2026-02-01T00:00:00Z'),
      rec('early', {}, created: '2026-01-01T00:00:00Z'),
    ]);
    expect(c['early'], 'C-0001');
    expect(c['late'], 'C-0002');
  });
}
