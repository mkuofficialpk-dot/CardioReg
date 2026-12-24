import 'package:cardioreg/calc/scores.dart' show recalc;
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/features/icu/icu_view.dart';
import 'package:cardioreg/features/record/record_model.dart';
import 'package:cardioreg/features/record/record_screen.dart';
import 'package:cardioreg/features/record/section_layout.dart';
import 'package:cardioreg/fields.dart';
import 'package:cardioreg/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/records.dart';
import 'screen_test_kit.dart';

class _Patients extends TestPatients {
  _Patients(super.records);
  final saves = <List<String>>[];
  final gone = <String>[];
  @override
  Future<void> save(CaseRecord record, Person by, {Iterable<String> changed = const []}) async {
    await super.save(record.copy(), by, changed: changed);
    saves.add(changed.toList());
  }

  @override
  Future<void> delete(CaseRecord record, Person by) async {
    if (broken) throw StateError('disk');
    gone.add(record.id);
    records.removeWhere((r) => r.id == record.id);
  }
}

Map<String, Object?> icuStay({bool checked = true}) => {
      'arrival': '2026-10-01 14:00',
      'weight': 74,
      'strengths': {'norad': 4.0, 'adr': 4.0, 'dobu': 250.0},
      'readings': [
        for (var h = 0; h < 30; h++)
          {
            't': '2026-10-0${14 + h < 24 ? 1 : (14 + h < 48 ? 2 : 3)} ${((14 + h) % 24).toString().padLeft(2, '0')}:00',
            'hr': 96 - h ~/ 3,
            'sbp': 98 + h,
            'dbp': 54 + h ~/ 2,
            'spo2': h == 4 ? 86 : 98,
            'support': h < 7 ? 'Ventilator' : 'Oxygen',
            'urine': 40 + (h * 7) % 40,
            'drain': h < 12 ? 60 - h * 4 : 10,
            'drugs': {if (h < 14) 'norad': 5 - h ~/ 4, if (h < 6) 'dobu': 3},
            'ok': checked || h.isEven,
          },
      ],
      'events': [
        {'t': '2026-10-01 14:00', 'type': 'intubated', 'ok': true},
        {'t': '2026-10-01 20:30', 'type': 'extubated', 'ok': true},
        {'t': '2026-10-01 18:00', 'type': 'blood', 'product': 'PRBC', 'units': 1, 'ok': checked},
      ],
      'labs': [
        {'t': '2026-10-01 15:00', 'ph': 7.31, 'pco2': 41, 'lactate': 3.8, 'hb': 9.2, 'k': 4.1, 'ok': true},
        {'t': '2026-10-02 06:00', 'ph': 7.39, 'lactate': 1.6, 'creatinine': 1.4, 'k': 4.4, 'ok': true},
      ],
      'fluids': [
        {'date': '2026-10-01', 'shift': '15–22', 'in_iv': 1200, 'out_urine': 520, 'out_drain': 260, 'ok': true},
        {'date': '2026-10-01', 'shift': '22–07', 'in_iv': 900, 'in_oral': 200, 'out_urine': 610, 'out_drain': 160, 'ok': true},
      ],
    };

CaseRecord _case({Map<String, Object?> more = const {}, Set<String> unverified = const {}}) {
  final data = {...cabg(mrn: '10398', name: 'Khalid Mehmood'), 'procedure_category': 'CABG', 'urgency': 'Elective', 'creatinine': 1.1, ...more};
  recalc(data);
  return CaseRecord('c1', data, {...unverified}, '2026-10-01', '2026-10-05', boss.name, boss.name);
}

Future<void> _wait([int ms = 700]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  setUpAll(() async {
    loadFields();
    await loadFonts();
  });

  group('model', () {
    RecordModel open(_Patients p, {Person by = boss, void Function(String)? onLost}) => RecordModel(p.records.first, by, p, onLost: onLost);

    test('typing saves by itself once, and one Undo takes the whole word back', () async {
      final p = _Patients([_case()]), m = open(p);
      m.set('city', 'P');
      m.set('city', 'Pe');
      m.set('city', 'Peshawar');
      expect(m.save, SaveState.pending);
      await _wait();
      expect(p.saves, [
        ['city']
      ]);
      expect(m.save, SaveState.saved);
      m.undo();
      expect(m.data['city'], isNull);
      expect(m.canUndo, isFalse);
      m.dispose();
    });

    test('closing straight after typing still saves', () async {
      final p = _Patients([_case()]), m = open(p);
      m.set('city', 'Swat');
      m.dispose();
      await _wait(20);
      expect(p.records.single.data['city'], 'Swat');
    });

    test('a failed save keeps the change, and says so when the record is closed', () async {
      final lost = <String>[];
      final p = _Patients([_case()])..broken = true;
      final m = open(p, onLost: lost.add);
      m.set('city', 'Swat');
      await _wait();
      expect(m.save, SaveState.failed);
      p.broken = false;
      await m.flush();
      expect(m.save, SaveState.saved);
      expect(p.saves.single, ['city']);
      p.broken = true;
      m.set('city', 'Dir');
      m.dispose();
      await _wait(20);
      expect(lost, ['Khalid Mehmood']);
    });

    test('a deleted record is not saved again on closing', () async {
      final p = _Patients([_case()]), m = open(p);
      m.set('city', 'Swat');
      await m.delete();
      m.dispose();
      await _wait();
      expect(p.saves, isEmpty);
      expect(p.records, isEmpty);
    });

    test('confirming counts down and can be undone', () {
      final m = open(_Patients([_case(unverified: {'age', 'creatinine', 'height_cm'})]));
      final risk = Fields.sections.firstWhere((s) => s.id == 'risk');
      expect(m.toCheckCount, 3);
      expect(m.next!.id, 'demo');
      expect(m.toCheck(risk), ['height_cm', 'creatinine']);
      m.confirm(m.toCheck(risk));
      expect(m.toCheckCount, 1);
      m.undo();
      expect(m.toCheckCount, 3);
      m.set('age', 60);
      expect(m.record.unverified, isNot(contains('age')));
      m.dispose();
    });

    test('ICU rows that nobody checked keep the section to check', () {
      final m = open(_Patients([_case(more: {'_icu': icuStay(checked: false)}, unverified: {'_icu'})]));
      final icu = Fields.sections.firstWhere((s) => s.id == 'icu');
      expect(m.progress(icu).toCheck, 16);
      m.icu.confirmAll(m.icu.tab);
      expect(m.progress(icu).toCheck, 1);
      expect(m.record.unverified, contains('_icu'));
      expect(m.data['ventilation_hrs'], 6.5);
      m.dispose();
    });

    test('every field of every section has its place', () {
      for (final s in Fields.sections.where((s) => s.id != 'icu')) {
        final groups = groupsOf(s);
        expect({for (final g in groups) ...g.$2.map((f) => f.k)}, {for (final f in s.fields) f.k}, reason: s.id);
        expect(groups.map((g) => g.$1), isNot(contains('More')), reason: s.id);
      }
      (String, String?) unit(String k) => nameAndUnit(Fields.byKey[k]!);
      expect(unit('lvedd'), ('LVEDD', 'mm'));
      expect(unit('hep_b'), ('Hepatitis B (HBsAg)', null));
      expect(unit('blood_units'), ('PRBC', 'units'));
    });
  });

  for (final (name, size, text) in devices) {
    group(name, () {
      final phone = size.width < 900;
      Future<(_Patients, Object? Function())> open(WidgetTester t, CaseRecord r, {String? start, Person by = boss}) async {
        final p = _Patients([r]);
        final answer = await openScreen(t, TestServices(p), RecordScreen(record: r, person: by, startSection: start), size: size, text: text);
        return (p, answer);
      }

      Future<void> tap(WidgetTester t, Finder f) async {
        await t.ensureVisible(f.first);
        await t.pumpAndSettle();
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      Future<void> section(WidgetTester t, String title) => tap(t, find.text(title));

      testWidgets('sections, a value, save, undo', (t) async {
        final (p, _) = await open(t, _case());
        await shot(t, 'record-$name-open');
        await section(t, 'Echo & valve assessment');
        final lvef = find.descendant(of: find.byKey(const ValueKey('lvef')), matching: find.byType(TextField));
        await t.enterText(lvef, '45');
        await tap(t, find.text('Moderate (31-50%)'));
        await t.pump(const Duration(milliseconds: 700));
        await t.pumpAndSettle();
        expect(p.records.single.data['lvef'], 45);
        expect(find.textContaining('Saved'), findsWidgets);
        await shot(t, 'record-$name-echo');
        await t.tap(find.byTooltip('Undo'));
        await t.tap(find.byTooltip('Undo'));
        await t.pumpAndSettle();
        expect(t.widget<TextField>(lvef).controller!.text, isEmpty);
        await tap(t, find.text('Next: Operation'));
        expect(find.text('Next: CABG details'), findsOneWidget);
        if (phone) {
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          expect(find.textContaining('Continue:'), findsOneWidget);
        }
        await t.pump(const Duration(seconds: 1));
      });

      testWidgets('values to check, and a value that cannot be right', (t) async {
        final (p, _) = await open(t,
            _case(more: {'cpb_time': 68, 'xclamp_time': 104, 'cardioplegia_type': 'del Nido', 'cardioplegia_vol': 1500, 'lowest_temp': 32}, unverified: {'cpb_time', 'xclamp_time', 'cardioplegia_type', 'cardioplegia_vol'}));
        if (phone) {
          expect(find.text('Check 4 values'), findsOneWidget);
          await t.tap(find.text('Check 4 values'));
          await t.pumpAndSettle();
        }
        expect(find.textContaining('longer than bypass time'), findsOneWidget);
        await shot(t, 'record-$name-check');
        await tap(t, find.widgetWithText(TextButton, 'Confirm'));
        await tap(t, find.text('I checked all 3, confirm'));
        await t.pump(const Duration(seconds: 1));
        expect(p.records.single.unverified, isEmpty);
        await t.pump(const Duration(seconds: 10));
        await t.pumpAndSettle();
      });

      testWidgets('grafts', (t) async {
        final (p, _) = await open(t, _case(more: {
          'graft_list': [
            {'conduit': 'LIMA', 'target': 'LAD', 'config': 'Single', 'flow': 38, 'pi': 1.9}
          ]
        }));
        await section(t, 'CABG details');
        await tap(t, find.widgetWithText(KitPill, 'OM'));
        await tap(t, find.widgetWithText(KitPill, 'PDA'));
        await shot(t, 'record-$name-grafts');
        await tap(t, find.text('Add 2 grafts'));
        await t.pump(const Duration(seconds: 1));
        expect([for (final g in p.records.single.data['graft_list'] as List) '${g['conduit']} ${g['target']}'], ['LIMA LAD', 'SVG OM', 'SVG PDA']);
        await tap(t, find.text('SVG to OM'));
        await shot(t, 'record-$name-graft');
        await tap(t, find.text('Remove'));
        await t.pump(const Duration(seconds: 1));
        expect(p.records.single.data['graft_list'], hasLength(2));
        await t.pump(const Duration(seconds: 10));
        await t.pumpAndSettle();
      });

      testWidgets('INR, scores and the menu', (t) async {
        await open(
            t,
            _case(more: {
              'procedure_category': 'Valve',
              'target_inr': '2.0–3.0',
              'inr_log': [
                for (final (d, v, w) in const [('2026-10-05', 1.4, 5), ('2026-10-12', 2.3, 5), ('2026-10-31', 3.4, 5), ('2026-11-27', 2.6, 4), ('2026-12-12', 2.4, 4)])
                  {'date': d, 'inr': v, 'dose': w}
              ],
            }));
        await section(t, 'Anticoagulation (valve cases)');
        expect(find.text('Above range'), findsOneWidget);
        await shot(t, 'record-$name-inr');
        await tap(t, find.text('Add INR reading'));
        await shot(t, 'record-$name-inr-add');
        await t.tapAt(const Offset(10, 10));
        await t.pumpAndSettle();
        if (phone) {
          await t.tap(find.byTooltip('Back'));
          await t.pumpAndSettle();
        }
        await tap(t, find.text('EuroSCORE II'));
        expect(find.text('Needs weight of intervention'), findsOneWidget);
        await shot(t, 'record-$name-scores');
        await tap(t, find.text('Needs weight of intervention'));
        expect(find.text('Weight of intervention'), findsOneWidget);
        await t.tap(find.byTooltip('More'));
        await t.pumpAndSettle();
        await shot(t, 'record-$name-menu');
        await t.tap(find.text('Delete record'));
        await t.pumpAndSettle();
        await shot(t, 'record-$name-delete');
      });

      testWidgets('ICU: every tab, and what it fills in after surgery', (t) async {
        await open(t, _case(more: {'_icu': icuStay(checked: false), 'ventilation_hrs': null}, unverified: {'_icu'}));
        await section(t, 'ICU stay');
        expect(find.byType(IcuView), findsOneWidget);
        await shot(t, 'icu-$name-hours');
        for (final tab in ['Chart', 'Events', 'Labs', 'Fluids']) {
          await t.tap(find.text(tab));
          await shot(t, 'icu-$name-${tab.toLowerCase()}');
        }
        await t.tap(find.text('Hours'));
        await t.pumpAndSettle();
        await tap(t, find.text('I checked all 15, confirm'));
        if (phone) {
          await t.tap(find.byTooltip('Back'));
          await t.pumpAndSettle();
        }
        await section(t, 'Post-op course & outcome');
        expect(find.text('Worked out from the ICU record'), findsOneWidget);
        await shot(t, 'record-$name-postop');
        await t.pump(const Duration(seconds: 10));
        await t.pumpAndSettle();
      });

      testWidgets('ICU not started, and deleting', (t) async {
        final (p, answer) = await open(t, _case());
        await section(t, 'ICU stay');
        await shot(t, 'icu-$name-empty');
        if (phone) {
          await t.tap(find.byTooltip('Back'));
          await t.pumpAndSettle();
        }
        await t.tap(find.byTooltip('More'));
        await t.pumpAndSettle();
        await t.tap(find.text('Delete record'));
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(FilledButton, 'Delete record'));
        await t.pumpAndSettle();
        expect(p.gone, ['c1']);
        expect((answer() as CaseRecord).id, 'c1');
      });

      testWidgets('a save that fails stays in sight; opened for one section, back leads out', (t) async {
        final (p, _) = await open(t, _case(), start: 'fu');
        p.broken = true;
        await tap(t, find.text('Today'));
        await t.pump(const Duration(milliseconds: 700));
        await t.pumpAndSettle();
        expect(find.text('The last change is not saved'), findsOneWidget);
        await shot(t, 'record-$name-failed');
        p.broken = false;
        await tap(t, find.text('Try again'));
        expect(find.text('The last change is not saved'), findsNothing);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.byType(RecordScreen), findsNothing);
      });
    });
  }
}
