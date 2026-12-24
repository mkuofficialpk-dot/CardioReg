// Add a patient: the rules without any screen, then the screen on three devices.

import 'dart:async';

import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/features/new_patient/new_patient_model.dart';
import 'package:cardioreg/features/new_patient/new_patient_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/records.dart';
import 'screen_test_kit.dart';

/// Answers a look-up only when the test says so.
class _Slow extends TestPatients {
  _Slow(super.records);
  final waiting = <String, Completer<void>>{};
  @override
  Future<MrnMatches> byMrn(String mrn, Person viewer) async {
    await (waiting[mrn] = Completer<void>()).future;
    return super.byMrn(mrn, viewer);
  }
}

CaseRecord _old({String id = 'old', String by = 'Dr. Test Boss', String surgery = '2026-10-01'}) =>
    CaseRecord(id, cabg(mrn: 'MR-1', name: 'Test Old', surgery: surgery, surgeon: by), {}, '', '', by, by);

void main() {
  setUpAll(() async {
    loadFields();
    await loadFonts();
  });

  group('model', () {
    test('typing needs a number that nobody has; a scan or Claude brings its own', () async {
      final m = NewPatientModel(TestPatients([_old()]), boss);
      expect(m.canContinue, isFalse);
      m.choose(FillWay.claude);
      expect(m.canContinue, isTrue);
      m.choose(FillWay.type);
      await m.typeMrn('mr-1');
      expect(m.found.single.id, 'old');
      expect(m.canContinue, isFalse);
      await m.typeMrn('mr-2');
      expect(m.canContinue, isTrue);
    });

    test('no record can be made while the number is still being looked up', () async {
      final p = _Slow([_old()]);
      final m = NewPatientModel(p, boss);
      final look = m.typeMrn('MR-1');
      expect(m.canContinue, isFalse);
      p.waiting['MR-1']!.complete();
      await look;
      expect(m.found, hasLength(1));
    });

    test('a late answer for an earlier number is dropped', () async {
      final p = _Slow([_old()]);
      final m = NewPatientModel(p, boss);
      final first = m.typeMrn('MR-1'), second = m.typeMrn('MR-12');
      p.waiting['MR-12']!.complete();
      await second;
      p.waiting['MR-1']!.complete();
      await first;
      expect(m.found, isEmpty);
      expect(m.canContinue, isTrue);
    });

    test('another surgeon’s patient: only that the number exists', () async {
      final m = NewPatientModel(TestPatients([_old(by: otherRegistrar.name)]), registrar);
      await m.typeMrn('MR-1');
      expect(m.elsewhere, isTrue);
      expect(m.found, isEmpty);
      expect(m.canContinue, isFalse);
    });

    test('a new operation copies who the patient is, not the last operation', () async {
      final p = TestPatients([_old()]);
      final m = NewPatientModel(p, boss)..toggleProcedure('Valve');
      await m.typeMrn('MR-1');
      final r = (await m.create(from: m.found.single))!;
      expect(r.data['name'], 'Test Old');
      expect(r.data['procedure_category'], 'Valve');
      expect(r.data['surgery_date'], isNull);
      expect(r.data['discharge_status'], isNull);
    });

    test('a failed save can be tried again; a failed look-up says so', () async {
      final p = TestPatients()..broken = true;
      final m = NewPatientModel(p, boss);
      await m.typeMrn('MR-5');
      expect(m.lookupFailed, isTrue);
      expect(await m.create(), isNull);
      expect(m.busy, isFalse);
      p.broken = false;
      expect((await m.create())!.mrn, 'MR-5');
    });
  });

  for (final (name, size, text) in devices) {
    testWidgets('$name: a known number, then a new patient', (t) async {
      final p = TestPatients([_old(), _old(id: 'older', surgery: '2020-02-03')]);
      final answer = await openScreen(t, TestServices(p), const NewPatientScreen(person: boss), size: size, text: text);
      await shot(t, '$name/s01-empty');
      await t.enterText(find.byType(TextField).first, 'MR-1');
      await t.pumpAndSettle();
      expect(find.textContaining('Already in CardioReg: Test Old, 62, Male'), findsOneWidget);
      await shot(t, '$name/s01-known');
      await t.enterText(find.byType(TextField).first, 'MR-9');
      await t.pumpAndSettle();
      final list = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text('Add the patient’s file'), 120, scrollable: list);
      await t.tap(find.text('Add the patient’s file'));
      await shot(t, '$name/s01-new');
      await t.scrollUntilVisible(find.text('Type it in'), -60, scrollable: list);
      await t.tap(find.text('Type it in'));
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect((answer()! as CaseRecord).mrn, 'MR-9');
    });
  }

  testWidgets('buttons are big enough and named', (t) async {
    final semantics = t.ensureSemantics();
    await openScreen(t, TestServices(TestPatients([_old()])), const NewPatientScreen(person: boss), size: const Size(390, 806));
    await t.enterText(find.byType(TextField).first, 'MR-1');
    await t.pumpAndSettle();
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(t, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });
}
