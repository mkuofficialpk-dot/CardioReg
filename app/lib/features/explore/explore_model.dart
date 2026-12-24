import 'package:flutter/foundation.dart';

import '../../data/analysis.dart';
import '../../data/checks.dart';
import '../../data/export_files.dart';
import '../../data/filters.dart';
import '../../data/prefs.dart';
import '../../data/reports.dart';
import '../../domain/domain.dart';
import '../../fields.dart';

/// A saved group is a rule, so new patients who match it join by themselves.
typedef SavedGroup = ({String id, String name, Query query});

enum AnalysisMode {
  describe('Describe'),
  compare('Compare'),
  outcomes('Outcomes'),
  trends('Trends'),
  risk('Risk check');

  const AnalysisMode(this.title);
  final String title;
}

/// What the right side of the tablet shows. On a phone the last two are pages of their own.
enum ExploreView { patients, analysis, quality }

/// A group of patients, found with filters, and its analysis. Lives as long as someone is signed in, so the group stays
/// the same while switching between tabs.
class ExploreModel extends ChangeNotifier {
  ExploreModel(this._patients, this._groups, this._audit, this._person) : _query = _lastUsed[_person.id] ?? const Query();
  final PatientRepository _patients;
  final GroupRepository _groups;
  final AuditLog _audit;
  final Person _person;

  static const _tipKey = 'explore_tip_seen';

  List<CaseRecord> all = const [];
  bool loaded = false, failed = false, showTip = false;
  bool _closed = false;
  List<SavedGroup> groups = const [];
  ExploreView view = ExploreView.patients;

  /// Each person finds their filters again after the app locked itself. Forgotten when the app closes.
  static final _lastUsed = <String, Query>{};
  Query _query;
  Query get query => _query;

  List<CaseRecord>? _matches;
  List<CaseRecord> get matches => _matches ??= [for (final r in all) if (_query.test(r.data)) r];

  Future<void> load() async {
    failed = false;
    try {
      all = await _patients.all(_person);
      groups = [
        for (final g in await _groups.all())
          if (_ruleOf(g) case final q?) (id: '${g['id']}', name: '${g['name']}', query: q),
      ];
      showTip = await Prefs.get(_tipKey) != '1';
      loaded = true;
    } catch (e) {
      debugPrint('Explore: ${e.runtimeType}');
      failed = true;
    }
    _refigure();
  }

  static Query? _ruleOf(Map<String, Object?> g) {
    try {
      return Query.fromJson('${g['rules']}');
    } catch (_) {
      return null; // one damaged group must not hide the others
    }
  }

  void _refigure() {
    _matches = null;
    _analysis = null;
    _issues = null;
    _tell();
  }

  void show(ExploreView v) {
    view = v;
    _tell();
  }

  void tipDone() {
    showTip = false;
    Prefs.set(_tipKey, '1').ignore();
    _tell();
  }

  // ------------------------------------------------------------------ filters

  void setQuery(Query q) {
    _query = _lastUsed[_person.id] = q;
    _refigure();
  }

  Cond? filterOn(String key) => _query.conds.where((c) => c.key == key).firstOrNull;

  /// Adds the filter, or puts it in place of the one on the same field.
  void apply(Cond c) {
    final i = _query.conds.indexWhere((x) => x.key == c.key);
    setQuery(_query.withCond(c, replace: i >= 0 ? i : null));
  }

  void remove(String key) {
    final i = _query.conds.indexWhere((c) => c.key == key);
    if (i >= 0) setQuery(_query.without(i));
  }

  /// The patients who match every other filter: the numbers beside the choices count only them.
  List<Map<String, Object?>> around(String key) {
    final others = Query([for (final c in _query.conds) if (c.key != key) c], _query.any);
    return [for (final r in all) if (others.test(r.data)) r.data];
  }

  /// Patients who are left out only because the field was never filled in.
  List<String> get leftOut {
    if (_query.any) return const [];
    final notes = <String>[];
    for (final c in _query.conds.where((c) => c.needsValue)) {
      final n = around(c.key).where((d) => !filled(valueOf(c.key, d))).length;
      if (n > 0) notes.add('$n ${n == 1 ? 'patient has' : 'patients have'} no ${labelOf(c.key)} recorded and ${n == 1 ? 'is' : 'are'} left out.');
    }
    return notes;
  }

  static List<(String, Query)> quick(DateTime today) => [
        ('Over 70', const Query([Cond(Derived.ageGroup, 'in', values: ['70+'])])),
        ('Low EF, 30% or less', const Query([Cond('lvef', 'range', max: 30, label: '30% or less')])),
        ('Emergency or salvage', const Query([Cond('urgency', 'in', values: ['Emergency', 'Salvage'])])),
        ('Mechanical valves', const Query([Cond('valve_type', 'in', values: ['Mechanical'])])),
        ('Died', const Query([Cond(Derived.died, 'in', values: ['Yes'])])),
        ('This year', Query([Cond(Derived.year, 'in', values: ['${today.year}'])])),
      ];

  // ------------------------------------------------------------------ saved groups

  SavedGroup? get openGroup {
    if (_query.isEmpty) return null;
    final now = _query.toJson();
    return groups.where((g) => g.query.toJson() == now).firstOrNull;
  }

  int sizeOf(SavedGroup g) => all.where((r) => g.query.test(r.data)).length;

  /// The name of the saved group, or the filters in words.
  String get groupName => openGroup?.name ?? (_query.isEmpty ? 'All patients' : _query.conds.map((c) => c.describe()).join(_query.any ? ' or ' : ', '));

  Future<bool> saveGroup(String name) => _try(() async {
        await _groups.save(name.trim(), _query.toJson(), _person);
        await load();
      });

  Future<bool> deleteGroup(SavedGroup g) => _try(() async {
        await _groups.delete(g.id, _person);
        if (split == 'cohort:${g.id}') split = 'sex';
        await load();
      });

  // ------------------------------------------------------------------ analysis

  AnalysisMode mode = AnalysisMode.describe;

  /// A field, or 'cohort:<id>' for a saved group against everyone else.
  String split = 'sex';

  /// Null: the whole group together.
  String? outcomeSplit;
  List<String> variables = [...defaultVariables];

  Analysis? _analysis;

  /// Null when nobody is in the group.
  Analysis? get analysis => matches.isEmpty ? null : _analysis ??= _analyse([for (final r in matches) r.data]);

  Analysis _analyse(List<Map<String, Object?>> g) {
    switch (mode) {
      case AnalysisMode.describe:
        return describe(g, variables);
      case AnalysisMode.compare:
        if (!split.startsWith('cohort:')) return compare(splitBy(split, g), variables, splitLabel: labelOf(split));
        final s = groups.where((x) => 'cohort:${x.id}' == split).firstOrNull;
        if (s == null) return compare(const {}, variables, splitLabel: 'saved group');
        return compare({
          s.name: [for (final d in g) if (s.query.test(d)) d],
          'Everyone else': [for (final d in g) if (!s.query.test(d)) d],
        }, variables, splitLabel: s.name);
      case AnalysisMode.outcomes:
        return outcomes(outcomeSplit == null ? {'All': g} : splitBy(outcomeSplit!, g), outcomeKeys());
      case AnalysisMode.trends:
        return trends(g);
      case AnalysisMode.risk:
        return riskCheck(g);
    }
  }

  String splitName(String? key) {
    if (key == null) return 'Not split, the whole group';
    if (!key.startsWith('cohort:')) return labelOf(key);
    final s = groups.where((x) => 'cohort:${x.id}' == key).firstOrNull;
    return s == null ? 'A saved group' : '${s.name}, against everyone else';
  }

  void setMode(AnalysisMode m) => _reanalyse(() => mode = m);
  void setSplit(String key) => _reanalyse(() => split = key);
  void setOutcomeSplit(String? key) => _reanalyse(() => outcomeSplit = key);
  void setVariables(List<String> keys) => _reanalyse(() => variables = keys);

  void _reanalyse(VoidCallback change) {
    change();
    _analysis = null;
    _tell();
  }

  // ------------------------------------------------------------------ sharing

  String fileName(String ending) => 'CardioReg-${mode.name}-${DateTime.now().toIso8601String().substring(0, 10)}.$ending';

  Future<Uint8List> pdf() async => analysisPdf(analysis!,
      group: '${_query.describe()} · ${matches.length} patients', unit: await Prefs.get('unit_name') ?? '', by: _person.name);
  Uint8List csv() => csvFile(analysis!.table);

  Future<void> shared(String format) => _try(() => _audit.add(_person, 'analysis exported', detail: '${analysis!.table.title} · $format'));

  static const questions = [
    (
      title: 'Describe this group',
      note: 'A Table 1 and its main points',
      ask: 'Describe this cohort as a Table 1 (mean ± SD or median [IQR] for numbers, n (%) for categories), then summarise the key features in plain language.'
    ),
    (
      title: 'Compare groups',
      note: 'The right test for each line',
      ask: 'Compare clinically meaningful subgroups in this data (for example by procedure, pump use or diabetes). Choose the correct statistical test for each variable and report p-values and effect sizes.'
    ),
    (
      title: 'What predicts the outcome',
      note: 'Death, AKI or a long ICU stay',
      ask: 'Which variables are associated with death, AKI or prolonged ICU stay? Use univariate tests first, then a multivariable logistic regression only if the number of events allows it. State the limitations clearly.'
    ),
    (
      title: 'Draft methods and results',
      note: 'In journal style',
      ask: 'Write a methods and results section in journal style for a study based on this data, including the statistical methods used.'
    ),
  ];

  /// The question with the group's data. Names, MR numbers, phone numbers and guardian names are never in it.
  String textForClaude(int question) {
    final table = customTable(matches, [...variables, for (final k in outcomeKeys()) if (!variables.contains(k)) k],
        hideNames: true, codes: caseCodes(all));
    return (StringBuffer()
          ..writeln('You are helping a cardiac surgeon analyse registry data from his unit.')
          ..writeln()
          ..writeln('Question: ${questions[question].ask}')
          ..writeln()
          ..writeln('Group: ${_query.describe()} (${matches.length} patients).')
          ..writeln('Data below is CSV, one row per operation. Empty cells mean not recorded. Patients are anonymous case codes.')
          ..writeln()
          ..write(toCsv(table).replaceFirst('\uFEFF', '')))
        .toString();
  }

  Future<void> sentToClaude(int question) =>
      _try(() => _audit.add(_person, 'sent to Claude', detail: '${questions[question].title} · ${matches.length} patients · anonymous'));

  // ------------------------------------------------------------------ data quality

  static const issueKinds = {'odd': 'Unusual', 'missing': 'Missing', 'unchecked': 'Unchecked'};
  String issueKind = 'odd';

  List<(CaseRecord, Issue)>? _issues;
  List<(CaseRecord, Issue)> get issues => _issues ??= [for (final r in matches) for (final i in recordIssues(r)) (r, i)];
  int issueCount(String kind) => issues.where((e) => e.$2.kind == kind).length;
  List<(CaseRecord, Issue)> get issuesShown => [for (final e in issues) if (e.$2.kind == issueKind) e];

  void showIssues(String kind) {
    issueKind = kind;
    _tell();
  }

  /// How full the records of the group are, in percent. Only sections that belong to a patient's operation count.
  ({int? all, List<(String, int)> sections}) get completeness {
    var full = 0, total = 0;
    final list = <(String, int)>[];
    for (final s in Fields.sections) {
      var f = 0, t = 0;
      for (final r in matches.where((r) => r.applies(s))) {
        final p = r.progress(s);
        f += p.filled;
        t += p.total;
      }
      if (t == 0) continue;
      full += f;
      total += t;
      list.add((s.title, (f * 100 / t).round()));
    }
    return (all: total == 0 ? null : (full * 100 / total).round(), sections: list);
  }

  // ------------------------------------------------------------------

  Future<bool> _try(Future<void> Function() job) async {
    try {
      await job();
      return true;
    } catch (e) {
      debugPrint('Explore: ${e.runtimeType}');
      return false;
    }
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

/// One line of the describe table: a number, a yes or no, or a choice with its answers.
class DescribeLine {
  DescribeLine(this.label, this.missing);
  final String label;
  final int missing;

  /// "61.3 ± 8.2" and "62 [55–68]", or "14 (100%)".
  final List<String> values = [];

  /// The answers of a choice, each with "11 (78.6%)".
  final List<(String, String)> answers = [];

  /// The lines of a describe table. A yes or no stands in one line: how many have it.
  static List<DescribeLine> of(Table2 table) {
    final lines = <DescribeLine>[];
    for (final r in table.rows) {
      final label = '${r[0]}';
      if (label.startsWith('    ')) {
        lines.last.answers.add((label.trim(), '${r[2]}'));
        continue;
      }
      lines.add(DescribeLine(label, (r[3] as num?)?.toInt() ?? 0)..values.addAll('${r[2]}'.split('·').map((v) => v.trim()).where((v) => v.isNotEmpty)));
    }
    for (final l in lines) {
      if (l.answers.isEmpty || !l.answers.every((a) => a.$1 == 'Yes' || a.$1 == 'No')) continue;
      l.values.add(l.answers.where((a) => a.$1 == 'Yes').firstOrNull?.$2 ?? '0 (0%)');
      l.answers.clear();
    }
    return lines;
  }
}
