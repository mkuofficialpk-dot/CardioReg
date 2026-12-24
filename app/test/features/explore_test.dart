import 'package:cardioreg/app/services.dart';
import 'package:cardioreg/data/filters.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/features/explore/explore_model.dart';
import 'package:cardioreg/features/explore/explore_screen.dart';
import 'package:cardioreg/fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/records.dart';
import 'screen_test_kit.dart';

const _boss = Person('explore-boss', 'Dr. Test Consultant', Roles.consultant);

class _Groups implements GroupRepository {
  final rows = <Map<String, Object?>>[];
  bool broken = false;
  @override
  Future<List<Map<String, Object?>>> all() async => [...rows];
  @override
  Future<void> save(String name, String rules, Person by) async =>
      broken ? throw StateError('disk') : rows.add({'id': 'g${rows.length}', 'name': name, 'rules': rules});
  @override
  Future<void> delete(String id, Person by) async => rows.removeWhere((r) => r['id'] == id);
}

class _Services extends TestServices {
  _Services(super.patients, this.groups, super.audit);
  @override
  final GroupRepository groups;
}

List<CaseRecord> _many() => [
      for (var i = 0; i < 40; i++)
        CaseRecord(
          '$i',
          {
            ...cabg(mrn: 'T-${100 + i}', name: 'Test Patient ${i + 1}', surgery: '${2024 + i % 3}-0${1 + i % 9}-15'),
            'age': 45 + i % 35,
            'sex': i % 3 == 0 ? 'Female' : 'Male',
            'diabetes': i % 2 == 0 ? 'Yes' : 'No',
            if (i % 10 != 0) 'lvef': 25 + i % 40,
            'euroscore2': (0.8 + i % 12).toStringAsFixed(1),
            'cpb_time': 80 + i,
            'xclamp_time': i == 3 ? 200 : 50 + i,
            'aki': i % 6 == 0 ? 'Yes' : 'No',
            'stroke': i == 7 ? 'Yes' : 'No',
            'discharge_status': i == 11 || i == 23 ? 'Died' : 'Alive',
          },
          i == 4 ? {'age'} : {},
          '2026-12-01T00:00:00Z',
          '2026-12-01T00:00:00Z',
          _boss.name,
          _boss.name,
        ),
    ];

void main() {
  late TestPatients patients;
  late _Groups groups;
  late TestAudit audit;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    loadFields();
    await loadFonts();
  });
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'explore_tip_seen': '1'});
    patients = TestPatients(_many());
    groups = _Groups();
    audit = TestAudit();
  });

  Future<ExploreModel> open() async {
    final m = ExploreModel(patients, groups, audit, _boss)..setQuery(const Query());
    addTearDown(m.dispose);
    await m.load();
    return m;
  }

  const diabetic = Cond('diabetes', 'in', values: ['Yes']);
  const lowEf = Cond('lvef', 'range', max: 40);

  group('model', () {
    test('filters narrow the group, and say who is left out for a missing value', () async {
      final m = await open();
      expect(m.matches, hasLength(40));
      m.apply(diabetic);
      expect(m.matches, hasLength(20));
      m.apply(lowEf);
      final both = m.matches.length;
      expect(m.leftOut, ['4 patients have no ${labelOf('lvef')} recorded and are left out.']);
      expect(m.around('lvef').where(lowEf.test).length, both);
      m.apply(const Cond('lvef', 'range', max: 30));
      expect([m.query.conds.length, m.matches.length < both], [2, true]);
      m
        ..remove('lvef')
        ..remove('nothing here');
      expect(m.matches, hasLength(20));
      m
        ..apply(lowEf)
        ..setQuery(m.query.withAny(true));
      expect([m.matches.length > 20, m.leftOut], [true, isEmpty]);
    });

    test('the filters are still there after the app locked itself', () async {
      (await open()).apply(diabetic);
      final again = ExploreModel(patients, groups, audit, _boss);
      final other = ExploreModel(patients, groups, audit, const Person('someone-else', 'Test Other', Roles.consultant));
      expect([again.query.conds.length, other.query.isEmpty], [1, true]);
    });

    test('a saved group is opened by its rule; a damaged one does not hide the others', () async {
      final m = await open();
      groups.rows.add({'id': 'bad', 'name': 'Broken', 'rules': '{'});
      m.apply(diabetic);
      expect([m.openGroup, m.groupName], [null, '${labelOf('diabetes')} is Yes']);
      expect(await m.saveGroup(' Diabetics '), isTrue);
      expect([m.groups.length, m.openGroup!.name, m.groupName, m.sizeOf(m.groups.single)], [1, 'Diabetics', 'Diabetics', 20]);
      m
        ..setMode(AnalysisMode.compare)
        ..setQuery(const Query())
        ..setSplit('cohort:${m.groups.single.id}');
      expect(m.analysis!.table.headers.sublist(1, 3), ['Diabetics (n=20)', 'Everyone else (n=20)']);
      await m.deleteGroup(m.groups.single);
      expect([m.groups, m.split], [isEmpty, 'sex']);
      groups.broken = true;
      expect(await m.saveGroup('x'), isFalse);
    });

    test('the charts show the numbers of the tables', () async {
      final m = await open()
        ..setMode(AnalysisMode.outcomes);
      final death = m.analysis!.rates.firstWhere((r) => r.label == labelOf(Derived.hospDeath));
      expect([death.events, death.known], [2, 40]);
      expect('${m.analysis!.table.rows.firstWhere((r) => r[0] == death.label)[1]}', startsWith('2/40 · 5.0%'));
      m.setMode(AnalysisMode.risk);
      final bands = m.analysis!.bands;
      expect(bands.fold<int>(0, (n, b) => n + b.patients), 40);
      expect(bands.fold<int>(0, (n, b) => n + b.seen), 2);
      expect([for (final b in bands) b.patients], [for (final r in m.analysis!.table.rows.take(bands.length)) r[1]]);
      m
        ..setMode(AnalysisMode.outcomes)
        ..setOutcomeSplit('sex');
      expect(m.analysis!.rates, isEmpty);
    });

    test('a yes or no takes one line, a choice shows its answers, missing values are counted', () async {
      final m = await open()
        ..setVariables(['age', 'diabetes', 'sex', 'lvef']);
      final lines = {for (final l in DescribeLine.of(m.analysis!.table)) l.label: l};
      expect(lines[labelOf('age')]!.values, hasLength(2));
      expect(lines[labelOf('diabetes')]!.values, ['20 (50.0%)']);
      expect([for (final a in lines[labelOf('sex')]!.answers) a.$1], unorderedEquals(['Male', 'Female']));
      expect(lines[labelOf('lvef')]!.missing, 4);
      m.apply(const Cond('diabetes', 'in', values: ['No']));
      expect(DescribeLine.of(m.analysis!.table)[1].values, ['0 (0%)']);
    });

    test('what goes to Claude has no names, numbers or phones', () async {
      final m = await open()
        ..setVariables(['age', 'name', 'mrn', 'phone']);
      final text = m.textForClaude(0);
      expect(text, isNot(contains('Test Patient')));
      expect(text, isNot(contains('T-10')));
      expect(text, contains('40 patients'));
      await m.sentToClaude(0);
      expect(audit.lines.single, contains('anonymous'));
    });

    test('data quality lists what to fix and how full the records are', () async {
      final m = await open();
      expect([m.issueCount('unchecked'), m.issueCount('odd') > 0], [1, true]);
      m.showIssues('unchecked');
      expect(m.issuesShown.single.$1.id, '4');
      expect(m.completeness.all, inInclusiveRange(1, 99));
    });

    test('a failed read keeps what was there and says so', () async {
      final m = await open();
      patients.broken = true;
      await m.load();
      expect([m.failed, m.all.length], [true, 40]);
    });
  });

  for (final (name, size, text) in devices) {
    group(name, () {
      final phone = name != 'tablet';
      late ExploreModel model;

      Future<void> start(WidgetTester t, {Query q = const Query()}) async {
        final AppServices s = _Services(patients, groups, audit);
        model = ExploreModel(patients, groups, audit, _boss)..setQuery(q);
        addTearDown(model.dispose);
        await openScreen(t, s, Scaffold(body: SafeArea(child: ExploreScreen(person: _boss, model: model))), size: size, text: text);
      }

      Future<void> tap(WidgetTester t, Finder f) async {
        await t.ensureVisible(f.first);
        await t.pumpAndSettle();
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      testWidgets('finding a group', (t) async {
        groups.rows.addAll([
          {'id': 'a', 'name': 'Diabetic CABG, low EF', 'rules': const Query([diabetic, lowEf]).toJson()},
          {'id': 'b', 'name': 'Diabetics', 'rules': const Query([diabetic]).toJson()},
        ]);
        await start(t);
        await shot(t, '$name-explore');
        await tap(t, find.text('Add filter'));
        await t.enterText(find.byType(TextField), 'lvef');
        await shot(t, '$name-add-filter');
        await tap(t, find.text(labelOf('lvef')));
        await t.enterText(find.byType(TextField).last, '40');
        await shot(t, '$name-filter-number');
        await tap(t, find.textContaining(RegExp(r'^Show \d+ patients')));
        expect(model.query.conds.single.max, 40);
        await tap(t, find.text('Add filter'));
        await tap(t, find.text('Sex'));
        await tap(t, find.text('Female'));
        await shot(t, '$name-filter-choice');
        await tap(t, find.textContaining(RegExp(r'^Show \d+ patient')));
        await shot(t, '$name-filtered');
        await t.drag(find.byType(Scrollable).first, const Offset(0, 600));
        await t.pumpAndSettle();
        await tap(t, find.text('Save group'));
        await t.enterText(find.byType(TextField), 'Women, low EF');
        await shot(t, '$name-save-group');
        await tap(t, find.text('Save'));
        expect(groups.rows.last['name'], 'Women, low EF');
        await t.drag(find.byType(Scrollable).first, const Offset(0, 600));
        await t.pumpAndSettle();
        await tap(t, find.text('Clear'));
        expect(model.matches, hasLength(40));
      });

      testWidgets('analysis', (t) async {
        await start(t);
        await tap(t, find.text('Analyse 40 patients'));
        await shot(t, '$name-describe');
        for (final m in AnalysisMode.values.skip(1)) {
          await tap(t, find.text(m.title));
          await shot(t, '$name-${m.name}');
        }
        await tap(t, find.text('Compare'));
        await tap(t, find.text('Change'));
        await t.enterText(find.byType(TextField), 'age group');
        await shot(t, '$name-split');
        await tap(t, find.text('Age group'));
        await shot(t, '$name-compare-many');
        expect(model.split, Derived.ageGroup);
        await tap(t, find.text('Ask Claude about this group'));
        await shot(t, '$name-ask');
        var copied = '';
        const launcher = MethodChannel('plugins.flutter.io/url_launcher');
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (c) async => true);
        addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, null));
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
          if (c.method == 'Clipboard.setData') copied = (c.arguments as Map)['text'] as String;
          return null;
        });
        await tap(t, find.text('Copy for Claude'));
        expect(copied, contains('case codes'));
        await tap(t, find.byTooltip('Share'));
        await shot(t, '$name-share');
      });

      testWidgets('data quality', (t) async {
        await start(t);
        await tap(t, find.textContaining('Data quality'));
        await shot(t, '$name-quality');
        await tap(t, find.textContaining('filled in'));
        await shot(t, '$name-sections');
      });

      testWidgets('nobody matches', (t) async {
        await start(t, q: const Query([Cond('age', 'range', min: 200)]));
        await shot(t, '$name-no-match');
        expect(find.text('No patients match'), findsOneWidget);
        expect(find.textContaining(phone ? 'Analyse 0' : 'Analyse'), findsNothing);
      });
    });
  }
}
