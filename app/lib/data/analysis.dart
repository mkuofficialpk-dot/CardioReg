// Turns a group of records into analysis tables. Each result is a Table2, so it can be shown on screen,
// exported to PDF/CSV/Excel, or copied — the numbers are always identical.
import '../calc/scores.dart' show toNum;
import '../fields.dart';
import 'filters.dart';
import '../domain/domain.dart';
import 'reports.dart';
import 'stats.dart';

class Analysis {
  final Table2 table;
  final List<String> findings; // plain-language highlights
  final List<String> notes; // warnings and method notes

  /// The same numbers as in [table], for the charts.
  final List<Rate> rates;
  final List<RiskBand> bands;
  const Analysis(this.table, {this.findings = const [], this.notes = const [], this.rates = const [], this.bands = const []});
}

/// How often something happened among [known] patients, with the 95% interval ([low] to [high], 0 to 1).
typedef Rate = ({String label, int events, int known, double low, double high});

/// Deaths before discharge in one EuroSCORE II band: [expected] by the score, and [seen].
typedef RiskBand = ({String label, int patients, double expected, int seen});

/// Default variables for Table 1 and comparisons.
const defaultVariables = [
  'age', 'sex', 'bmi', 'diabetes', 'hypertension', 'smoking', 'copd', 'nyha', 'lvef', 'euroscore2', 'urgency',
  'procedure_category', 'cpb_time', 'xclamp_time', 'ventilation_hrs', 'icu_hrs', 'los_days', 'aki', 'stroke',
  'reexploration', Derived.hospDeath, Derived.died,
];

/// Yes/No outcomes after surgery, for outcome rates.
List<String> outcomeKeys() => [
      Derived.hospDeath,
      Derived.died,
      'mortality_30d',
      for (final f in Fields.sections.firstWhere((s) => s.id == 'postop').fields)
        if (f.type == 's' && (f.opts ?? const []).contains('Yes') && f.k != 'mortality_30d') f.k,
      'readmission_30d',
      for (final f in Fields.sections.firstWhere((s) => s.id == 'fu').fields)
        if (f.type == 's' && (f.opts ?? const []).contains('Yes')) f.k,
    ].toSet().toList();

/// Fields that can split a group (choices and derived bands).
List<String> splitKeys() => [
      ...Derived.labels.keys,
      for (final s in Fields.sections)
        for (final f in s.fields)
          if (f.type == 's' || f.k == 'syntax_category') f.k,
    ];

bool isNumeric(String key) => kindOf(key) == Kind.number;

List<double> _nums(String key, List<Map<String, Object?>> g) =>
    [for (final d in g) if (toNum(valueOf(key, d)) case final v?) v];

String _numSummary(List<double> v) {
  if (v.isEmpty) return '—';
  if (v.length == 1) return fmt(v.first);
  return '${fmt(mean(v))} ± ${fmt(sd(v))}  ·  ${fmt(quantile(v, .5))} [${fmt(quantile(v, .25))}–${fmt(quantile(v, .75))}]';
}

List<String> _levels(String key, List<Map<String, Object?>> all) =>
    distinctValues(key, all).map((e) => e.$1).toList();

/// Table 1: describe one group.
Analysis describe(List<Map<String, Object?>> g, List<String> vars) {
  final rows = <List<Object?>>[];
  for (final k in vars) {
    final missing = g.where((d) => !filled(valueOf(k, d))).length;
    if (isNumeric(k)) {
      final v = _nums(k, g);
      rows.add([labelOf(k), v.length, _numSummary(v), missing]);
    } else {
      final present = g.length - missing;
      rows.add([labelOf(k), present, '', missing]);
      for (final lv in _levels(k, g)) {
        final c = g.where((d) => valueOf(k, d)?.toString() == lv).length;
        rows.add(['    $lv', '', '$c (${present == 0 ? 0 : (c * 100 / present).toStringAsFixed(1)}%)', '']);
      }
    }
  }
  return Analysis(
    Table2('Describe · ${g.length} patients', ['Variable', 'n', 'Value', 'Missing'], rows),
    notes: const ['Numbers: mean ± SD · median [IQR]. Categories: n (%) of patients with the value recorded.'],
  );
}

/// Compare groups defined by [splitKey] (or explicit named groups).
Analysis compare(Map<String, List<Map<String, Object?>>> groups, List<String> vars, {required String splitLabel}) {
  final names = groups.keys.where((k) => groups[k]!.isNotEmpty).toList();
  final gs = [for (final n in names) groups[n]!];
  final headers = ['Variable', for (final n in names) '$n (n=${groups[n]!.length})', 'p', 'Test'];
  final rows = <List<Object?>>[];
  final findings = <String>[];
  final notes = <String>{};
  var tests = 0;
  if (names.length < 2) {
    return Analysis(Table2('Compare by $splitLabel', headers, rows),
        notes: const ['Need at least two groups with patients to compare.']);
  }
  for (final k in vars) {
    if (isNumeric(k)) {
      final vals = [for (final g in gs) _nums(k, g)];
      if (vals.where((v) => v.length >= 2).length < 2) {
        rows.add([labelOf(k), for (final v in vals) _numSummary(v), '—', 'too few values']);
        continue;
      }
      final usable = [for (final v in vals) if (v.length >= 2) v];
      // Means are compared only when every group is large and roughly symmetric; skewed data such as
      // ICU hours or length of stay is compared by ranks (medians), as journals expect.
      final big = usable.every((v) => v.length >= 30);
      final skewed = usable.any((v) => skewness(v).abs() > 1);
      final parametric = big && !skewed;
      if (big && skewed) notes.add('Skewed numbers (e.g. hours or days) were compared with rank tests, even in large groups.');
      final r = usable.length == 2
          ? (parametric ? welch(usable[0], usable[1]) : mannWhitney(usable[0], usable[1]))
          : (parametric ? anova(usable) : kruskal(usable));
      tests++;
      rows.add([labelOf(k), for (final v in vals) _numSummary(v), fmtP(r.p), r.test]);
      if (r.p < 0.05) {
        // Describe the difference with the same statistic the test compared.
        final ms = [
          for (var i = 0; i < names.length; i++)
            if (vals[i].isNotEmpty) '${names[i]} ${fmt(parametric ? mean(vals[i]) : quantile(vals[i], .5))}',
        ];
        findings.add('${labelOf(k)} differs between groups (${parametric ? 'mean' : 'median'} ${ms.join(' vs ')}; p = ${fmtP(r.p)}).');
      }
    } else {
      final levels = _levels(k, gs.expand((g) => g).toList());
      if (levels.length < 2) {
        rows.add([labelOf(k), for (final _ in gs) '—', '—', 'one value only']);
        continue;
      }
      final table = [
        for (final g in gs) [for (final lv in levels) g.where((d) => valueOf(k, d)?.toString() == lv).length],
      ];
      final binary = levels.length == 2 && gs.length == 2;
      final show = binary && levels.contains('Yes') ? 'Yes' : null;
      final r = binary ? _twoByTwo(table) : chiSquare(table);
      if (r.warning != null) notes.add(r.warning!);
      tests++;
      String cell(int gi) {
        final n = table[gi].fold<int>(0, (a, b) => a + b);
        if (show != null) {
          final c = table[gi][levels.indexOf('Yes')];
          return '$c/$n (${n == 0 ? 0 : (c * 100 / n).toStringAsFixed(1)}%)';
        }
        return [for (var j = 0; j < levels.length; j++) '${levels[j]} ${n == 0 ? 0 : (table[gi][j] * 100 / n).toStringAsFixed(0)}%'].join(' · ');
      }

      rows.add([labelOf(k) + (show != null ? ' (Yes)' : ''), for (var i = 0; i < gs.length; i++) cell(i), fmtP(r.p), r.test]);
      if (r.p < 0.05) findings.add('${labelOf(k)} differs between groups (p = ${fmtP(r.p)}).');
    }
  }
  if (tests >= 10) {
    notes.add('Many comparisons were made ($tests). About 1 in 20 can look “significant” by chance — confirm key findings.');
  }
  if (gs.any((g) => g.length < 10)) notes.add('At least one group has fewer than 10 patients; results are not reliable.');
  notes.add('Numbers: Welch t-test or ANOVA when every group has 30+ values and the data is not skewed, '
      'otherwise Mann–Whitney (exact for small groups) or Kruskal–Wallis. '
      'Categories: Fisher’s exact (2×2 with small counts) or Pearson chi-square.');
  return Analysis(Table2('Compare by $splitLabel', headers, rows), findings: findings, notes: notes.toList());
}

TestResult _twoByTwo(List<List<int>> t) {
  final n = t.expand((r) => r).fold<int>(0, (a, b) => a + b);
  final rows = t.map((r) => r[0] + r[1]).toList(), cols = [t[0][0] + t[1][0], t[0][1] + t[1][1]];
  final small = [for (final r in rows) for (final c in cols) r * c / n].any((e) => e < 5);
  return small ? fisher(t[0][0], t[0][1], t[1][0], t[1][1]) : chiSquare(t);
}

/// Event rates with 95% Wilson confidence intervals, optionally per group.
Analysis outcomes(Map<String, List<Map<String, Object?>>> groups, List<String> keys) {
  final names = groups.keys.toList();
  final rows = <List<Object?>>[];
  final rates = <Rate>[];
  for (final k in keys) {
    final cells = <Object?>[];
    var any = false;
    for (final n in names) {
      final g = groups[n]!;
      final known = g.where((d) => filled(valueOf(k, d))).toList();
      final ev = known.where((d) => valueOf(k, d) == 'Yes').length;
      if (known.isNotEmpty) any = true;
      if (known.isEmpty) {
        cells.add('—');
      } else {
        final (lo, hi) = wilson(ev, known.length);
        if (names.length == 1) rates.add((label: labelOf(k), events: ev, known: known.length, low: lo, high: hi));
        cells.add('$ev/${known.length} · ${(ev * 100 / known.length).toStringAsFixed(1)}% (${(lo * 100).toStringAsFixed(1)}–${(hi * 100).toStringAsFixed(1)})');
      }
    }
    if (any) rows.add([labelOf(k), ...cells]);
  }
  return Analysis(
    Table2('Outcome rates', ['Outcome', for (final n in names) '$n (n=${groups[n]!.length})'], rows),
    rates: rates,
    notes: const ['Events / patients with the outcome recorded · % (95% confidence interval, Wilson method).'],
  );
}

/// Operations and deaths per year.
Analysis trends(List<Map<String, Object?>> g) {
  final years = <String, List<Map<String, Object?>>>{};
  for (final d in g) {
    final y = Derived.value(Derived.year, d)?.toString();
    if (y == null) continue;
    (years[y] ??= []).add(d);
  }
  final keys = years.keys.toList()..sort();
  final rows = <List<Object?>>[
    for (final y in keys)
      () {
        final list = years[y]!;
        final known = list.where((d) => Derived.value(Derived.hospDeath, d) != null).toList();
        final died = known.where((d) => Derived.value(Derived.hospDeath, d) == 'Yes').length;
        final es = _nums('euroscore2', list);
        return [
          y, list.length, known.isEmpty ? '—' : '${(died * 100 / known.length).toStringAsFixed(1)}%',
          es.isEmpty ? '—' : '${fmt(mean(es))}%',
        ];
      }(),
  ];
  return Analysis(Table2('Operations by year', ['Year', 'Operations', 'In-hospital mortality', 'Mean EuroSCORE II'], rows),
      notes: const [
        'In-hospital mortality: deaths before discharge, among patients with a discharge status recorded. '
            'Late deaths are left out so that older years are not penalised for longer follow-up.',
      ]);
}

/// Observed vs expected (EuroSCORE II) mortality by risk band — local validation of the score.
/// EuroSCORE II predicts in-hospital death, so only deaths before discharge count as observed.
Analysis riskCheck(List<Map<String, Object?>> g) {
  final bands = Derived.options[Derived.esBand]!;
  final rows = <List<Object?>>[];
  final chart = <RiskBand>[];
  var obsAll = 0, nAll = 0;
  var expAll = 0.0;
  String ci(int obs, double exp) {
    final (lo, hi) = oeInterval(obs, exp);
    return '${fmt(obs / exp)} (${fmt(lo)}–${fmt(hi)})';
  }

  for (final b in bands) {
    final list = g.where((d) => Derived.value(Derived.esBand, d) == b && Derived.value(Derived.hospDeath, d) != null).toList();
    if (list.isEmpty) {
      rows.add([b, 0, '—', '—', '—']);
      chart.add((label: b, patients: 0, expected: 0, seen: 0));
      continue;
    }
    final obs = list.where((d) => Derived.value(Derived.hospDeath, d) == 'Yes').length;
    final exp = _nums('euroscore2', list).fold<double>(0, (a, v) => a + v / 100);
    obsAll += obs;
    expAll += exp;
    nAll += list.length;
    chart.add((label: b, patients: list.length, expected: exp, seen: obs));
    rows.add([
      b, list.length, '${(obs * 100 / list.length).toStringAsFixed(1)}%', '${(exp * 100 / list.length).toStringAsFixed(1)}%',
      exp == 0 ? '—' : ci(obs, exp),
    ]);
  }
  rows.add(['All', nAll, nAll == 0 ? '—' : '${(obsAll * 100 / nAll).toStringAsFixed(1)}%',
      nAll == 0 ? '—' : '${(expAll * 100 / nAll).toStringAsFixed(1)}%', expAll == 0 ? '—' : ci(obsAll, expAll)]);
  final findings = <String>[];
  if (expAll > 0 && nAll > 0) {
    final r = obsAll / expAll;
    final (lo, hi) = oeInterval(obsAll, expAll);
    final range = 'O/E ${fmt(r)}, 95% CI ${fmt(lo)}–${fmt(hi)}';
    findings.add(hi < 1
        ? 'Fewer in-hospital deaths than EuroSCORE II predicts ($range).'
        : lo > 1
            ? 'More in-hospital deaths than EuroSCORE II predicts ($range).'
            : 'In-hospital deaths are not clearly different from what EuroSCORE II predicts ($range).');
  }
  return Analysis(
      Table2('Observed vs expected in-hospital mortality', ['EuroSCORE II band', 'Patients', 'Observed', 'Expected', 'O/E (95% CI)'], rows),
      findings: findings,
      bands: chart,
      notes: const [
        'Patients with a EuroSCORE II and a discharge status. Observed = deaths before discharge (what EuroSCORE II predicts). '
            'O/E below 1 means fewer deaths than predicted; the result is only clear when the whole 95% CI is below or above 1.',
      ]);
}

/// Splits records by a field's values (only values with patients).
Map<String, List<Map<String, Object?>>> splitBy(String key, List<Map<String, Object?>> g) {
  final out = <String, List<Map<String, Object?>>>{};
  for (final lv in _levels(key, g)) {
    out[lv] = g.where((d) => valueOf(key, d)?.toString() == lv).toList();
  }
  return out;
}

/// A table of chosen columns for a group (Explore › Export).
Table2 customTable(List<CaseRecord> recs, List<String> keys, {required bool hideNames, Map<String, String>? codes}) {
  final c = codes ?? caseCodes(recs);
  final cols = keys.where((k) => !(hideNames && identifyingKeys.contains(k))).toList();
  return Table2('Group', [
    if (hideNames) 'Case' else ...['MR No.', 'Patient'],
    for (final k in cols) labelOf(k),
  ], [
    for (final r in recs)
      [
        if (hideNames) c[r.id] else ...[r.mrn, r.name],
        for (final k in cols)
          () {
            final f = Fields.byKey[k];
            final v = valueOf(k, r.data);
            return f != null && (f.type == 'd' || f.type == 'l') ? showValue(f, v) : v;
          }(),
      ],
  ]);
}

/// Table as tab-separated text (pastes cleanly into Excel, ChatGPT or Claude).
String toTsv(Analysis a) {
  final b = StringBuffer()
    ..writeln(a.table.title)
    ..writeln(a.table.headers.join('\t'));
  for (final r in a.table.rows) {
    b.writeln(r.map((v) => (v ?? '').toString().trim()).join('\t'));
  }
  for (final f in a.findings) {
    b.writeln('• $f');
  }
  for (final n in a.notes) {
    b.writeln('Note: $n');
  }
  return b.toString();
}
