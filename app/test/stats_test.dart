// Reference values computed with SciPy 1.x (scipy.stats) for the same data.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:cardioreg/data/analysis.dart';
import 'package:cardioreg/data/filters.dart';
import 'package:cardioreg/data/stats.dart';
import 'package:cardioreg/fields.dart';

void main() {
  setUpAll(() => Fields.loadFromString(File('assets/fields.json').readAsStringSync()));

  const a = [12.1, 14.3, 11.8, 15.2, 13.9, 12.7, 14.8, 13.1];
  const b = [10.2, 11.5, 9.8, 12.1, 10.9, 11.3];
  const c = [9.1, 8.7, 10.2, 9.9, 8.5];
  const tol = 1e-6;

  test('Welch t-test', () => expect(welch(a, b).p, closeTo(0.0007757333228531107, tol)));
  test('Mann–Whitney U with a tie', () => expect(mannWhitney(a, b).p, closeTo(0.004464705671327198, tol)));
  test('Fisher exact 2×2', () => expect(fisher(3, 1, 1, 3).p, closeTo(0.48571428571428565, tol)));
  test('Chi-square 2×2', () => expect(chiSquare([[10, 20], [20, 10]]).p, closeTo(0.009823274507519235, tol)));
  test('Chi-square 2×3', () => expect(chiSquare([[10, 20, 30], [25, 15, 10]]).p, closeTo(0.0002789372227504811, tol)));
  test('One-way ANOVA', () => expect(anova([a, b, c]).p, closeTo(6.77732790251715e-06, 1e-9)));
  test('Kruskal–Wallis', () => expect(kruskal([a, b, c]).p, closeTo(0.0007645361769511235, tol)));
  test('Wilson interval', () {
    final (lo, hi) = wilson(5, 20);
    expect(lo, closeTo(0.11186170140766569, tol));
    expect(hi, closeTo(0.468700877618744, tol));
  });

  group('filters', () {
    final data = <Map<String, Object?>>[
      {'age': 72, 'diabetes': 'Insulin', 'procedure_category': 'CABG', 'surgery_date': '2026-03-02', 'lvef': 30},
      {'age': 55, 'diabetes': 'No', 'procedure_category': 'Valve', 'surgery_date': '2025-07-01', 'lvef': 60},
      {'age': 64, 'diabetes': 'Oral', 'procedure_category': 'CABG', 'surgery_date': '2026-01-15'},
    ];
    int count(Query q) => data.where(q.test).length;

    test('AND across fields, OR within a field', () {
      final q = const Query()
          .withCond(const Cond('procedure_category', 'in', values: ['CABG']))
          .withCond(const Cond('diabetes', 'in', values: ['Oral', 'Insulin']));
      expect(count(q), 2);
      expect(count(q.withAny(true)), 2);
    });
    test('number range and missing', () {
      expect(count(const Query([Cond('lvef', 'range', max: 35)])), 1);
      expect(count(const Query([Cond('lvef', 'missing')])), 1);
    });
    test('date range and derived groups', () {
      expect(count(const Query([Cond('surgery_date', 'dates', from: '2026-01-01')])), 2);
      expect(count(const Query([Cond(Derived.ageGroup, 'in', values: ['70+'])])), 1);
      expect(count(const Query([Cond(Derived.year, 'in', values: ['2025'])])), 1);
    });
    test('saved rules load back the same', () {
      final q = const Query([Cond('lvef', 'range', min: 20, max: 35), Cond('diabetes', 'in', values: ['Insulin'])], true);
      final back = Query.fromJson(q.toJson());
      expect(back.any, isTrue);
      expect(back.describe(), q.describe());
    });
  });

  group('mortality fixes', () {
    Map<String, Object?> pt(String status, {String late = 'No', double es = 4, String year = '2024'}) =>
        {'discharge_status': status, 'late_death': late, 'euroscore2': es, 'surgery_date': '$year-05-01'};

    test('risk check counts only in-hospital deaths', () {
      final g = [
        for (var i = 0; i < 18; i++) pt('Alive'),
        pt('Alive', late: 'Yes'), // late death: must NOT count as observed
        pt('Died'),
      ];
      final all = riskCheck(g).table.rows.last;
      expect(all[1], 20);
      expect(all[2], '5.0%'); // 1 of 20, not 2 of 20
    });

    test('yearly mortality leaves out late deaths', () {
      final g = [pt('Alive', late: 'Yes', year: '2020'), pt('Alive', year: '2020'), pt('Died', year: '2021'), pt('Alive', year: '2021')];
      final rows = trends(g).table.rows;
      expect(rows[0][2], '0.0%');
      expect(rows[1][2], '50.0%');
    });

    test('empty band stays empty, never 0%', () {
      final rows = riskCheck([pt('Alive', es: 1)]).table.rows;
      expect(rows[1][1], 0);
      expect(rows[1][2], '—');
    });

    test('O/E finding uses the confidence interval', () {
      // 2 deaths when 2 were expected: not clearly different.
      final g = [for (var i = 0; i < 48; i++) pt('Alive'), pt('Died'), pt('Died')];
      expect(riskCheck(g).findings.single, startsWith('In-hospital deaths are not clearly different'));
    });
  });

  group('test choice', () {
    test('skewed numbers in large groups use a rank test', () {
      final g = <Map<String, Object?>>[
        for (var i = 0; i < 80; i++) {'sex': i.isEven ? 'Male' : 'Female', 'icu_hrs': i % 10 == 0 ? 400.0 + i : 20.0 + i % 7},
      ];
      final row = compare(splitBy('sex', g), ['icu_hrs'], splitLabel: 'Sex').table.rows.single;
      expect(row.last, startsWith('Mann–Whitney'));
    });
    test('symmetric numbers in large groups use Welch', () {
      final g = <Map<String, Object?>>[
        for (var i = 0; i < 80; i++) {'sex': i.isEven ? 'Male' : 'Female', 'age': 40.0 + (i * 7) % 30},
      ];
      final row = compare(splitBy('sex', g), ['age'], splitLabel: 'Sex').table.rows.single;
      expect(row.last, 'Welch t-test');
    });
    test('small groups without ties get the exact Mann–Whitney', () {
      expect(mannWhitney([1.1, 2.3, 3.2], [4.4, 5.1, 6.9, 7.2]).test, 'Mann–Whitney U (exact)');
      expect(mannWhitney([1.1, 2.3, 3.2], [4.4, 5.1, 6.9, 7.2]).p, closeTo(0.05714285714285714, 1e-12));
    });
  });

  test('analysis tables are built', () {
    final g = [
      for (var i = 0; i < 40; i++)
        <String, Object?>{
          'age': 50 + i % 20, 'sex': i.isEven ? 'Male' : 'Female', 'aki': i % 5 == 0 ? 'Yes' : 'No',
          'discharge_status': i % 13 == 0 ? 'Died' : 'Alive', 'euroscore2': 1.0 + i % 7, 'surgery_date': '202${5 + i % 2}-02-01',
        },
    ];
    expect(describe(g, ['age', 'sex']).table.rows.length, 4);
    final cmp = compare(splitBy('sex', g), ['age', 'aki'], splitLabel: 'Sex');
    expect(cmp.table.rows.length, 2);
    expect(outcomes({'All': g}, [Derived.died, 'aki']).table.rows.length, 2);
    expect(trends(g).table.rows.length, 2);
    expect(riskCheck(g).table.rows.last.first, 'All');
  });
}
