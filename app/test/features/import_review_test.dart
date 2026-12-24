// The last check before values go into a record: the rules without any screen, then the screen on three devices.

import 'package:cardioreg/data/icu.dart';
import 'package:cardioreg/data/import_parser.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/features/import_review/import_model.dart';
import 'package:cardioreg/features/import_review/import_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/records.dart';
import 'screen_test_kit.dart';

CaseRecord _record([Map<String, Object?> more = const {}, Set<String> toCheck = const {}]) =>
    CaseRecord('r1', {...cabg(mrn: 'MR-1', name: 'Test One'), ...more}, {...toCheck}, '', '', boss.name, boss.name);

ImportResult _file(Map<String, Object?> values, {Set<String> unsure = const {}, Map<String, Object?>? icu, List<String> problems = const []}) =>
    ImportResult(values, problems, unsure, null, icu: icu);

Map<String, Object?> _icu() => {
      'arrival': '2026-11-10 08:00',
      'readings': [
        {'t': '2026-11-10 08:00', 'hr': 92, 'ok': false},
        {'t': '2026-11-10 09:00', 'hr': 88, 'ok': false},
      ],
    };

void main() {
  setUpAll(() async {
    FlutterSecureStorage.setMockInitialValues({});
    loadFields();
    await loadFonts();
  });

  group('model', () {
    late TestPatients patients;
    late TestAudit audit;
    ImportModel model({CaseRecord? target, Set<String> confirmed = const {}}) =>
        ImportModel(patients, audit, boss, target: target, confirmedKeys: confirmed, strengths: () async => defaultStrengths());

    setUp(() {
      patients = TestPatients([_record({'creatinine': 1.1, 'hb': 12.8}, {'hb'})]);
      audit = TestAudit();
    });

    test('a different value waits for a choice, and the record is not touched before that', () async {
      final m = model(target: patients.records.single);
      await m.use(_file({'creatinine': 1.4, 'platelets': 210, 'hb': 12.8}));
      expect({for (final r in m.rows) r.key: r.kind},
          {'creatinine': Difference.different, 'platelets': Difference.fresh, 'hb': Difference.same});
      expect(m.canApply, isFalse);
      expect(await m.apply(), isNull);
      m.choose('creatinine', fromFile: false);
      final r = (await m.apply())!;
      expect(r.data['creatinine'], 1.1);
      expect(r.data['platelets'], 210);
      expect(r.unverified, {'hb', 'platelets'});
      expect(audit.lines.single, contains('1 values'));
    });

    test('values confirmed in the reader go in as confirmed, also when the record has the same value', () async {
      final m = model(target: patients.records.single, confirmed: {'creatinine', 'hb'});
      await m.use(_file({'creatinine': 1.4, 'platelets': 210, 'hb': 12.8}));
      m.choose('creatinine', fromFile: true);
      expect((await m.apply())!.unverified, {'platelets'});
    });

    test('another MR number has to be confirmed as the same patient first', () async {
      final m = model(target: patients.records.single);
      await m.use(_file({'mrn': 'MR-2', 'platelets': 210}));
      m.choose('mrn', fromFile: false);
      expect(m.canApply, isFalse);
      m.confirmPatient();
      expect(m.canApply, isTrue);
    });

    test('a known patient: into that record, or a new operation with only their own details', () async {
      final m = model();
      await m.use(_file({'mrn': 'mr-1', 'creatinine': 1.4}));
      expect(m.known!.id, 'r1');
      expect(m.undecided, greaterThan(0));
      m.putInto(newOperation: true);
      expect(m.undecided, 0);
      final r = (await m.apply())!;
      expect(r.id, isNot('r1'));
      expect(r.data['name'], 'Test One');
      expect(r.data['surgery_date'], isNull);
      expect(r.unverified, containsAll(['mrn', 'creatinine']));
      expect(patients.records, hasLength(2));
    });

    test('a new patient is stored with the marks "to check" at once, ICU rows too', () async {
      final m = model();
      await m.use(_file({'mrn': 'MR-7', 'creatinine': 1.4}, icu: _icu()));
      final r = (await m.apply())!;
      expect(r.unverified, containsAll(['mrn', 'creatinine', '_icu']));
      expect((icuOf(r.data)!['readings'] as List), hasLength(2));
    });

    test('a failed save changes nothing and can be tried again; a failed log line never adds the patient twice', () async {
      final m = model();
      await m.use(_file({'mrn': 'MR-7', 'creatinine': 1.4}));
      patients.broken = true;
      expect(await m.apply(), isNull);
      expect(m.busy, isFalse);
      patients.broken = false;
      audit.broken = true;
      expect(await m.apply(), isNotNull);
      expect(patients.records.where((r) => r.mrn == 'MR-7'), hasLength(1));
    });

    test('text that is not a reply says why', () {
      final m = model()..readText('hello');
      expect(m.result, isNull);
      expect(m.error, isNotEmpty);
    });
  });

  final many = {
    'mrn': 'MR-1', 'creatinine': 1.4, 'hba1c': 6.9, 'platelets': 210, 'tlc': 9.4, 'lvef': 55, 'height_cm': 170, 'weight_kg': 78,
    'cpb_time': 94, 'xclamp_time': 62,
  };
  const found = {'creatinine': 'Lab reports, photo 5: “Creat 1.4 mg/dl”', 'hba1c': 'Lab reports, photo 2: “HbA1c 6.9%”'};

  for (final (name, size, text) in devices) {
    testWidgets('$name: values from the reader', (t) async {
      final p = TestPatients([_record({'creatinine': 1.1, 'hba1c': 6.9})]);
      final answer = await openScreen(
        t,
        TestServices(p),
        ImportScreen(
          person: boss,
          target: p.records.single,
          preparsed: _file(many, unsure: {'platelets'}, icu: _icu()),
          sources: found,
          confirmedKeys: const {'lvef', 'tlc', 'height_cm', 'hba1c'},
          intro: 'Values from 4 sections, put together from all their pages.',
          sourceLabel: 'the file',
        ),
        size: size,
        text: text,
      );
      await shot(t, '$name/s40-different');
      final list = find.byType(Scrollable).first;
      for (final v in ['File: 1.4', 'Record: 80']) {
        await t.scrollUntilVisible(find.text(v), 120, scrollable: list);
        await t.pumpAndSettle();
        await t.tap(find.text(v));
        await t.pumpAndSettle();
      }
      await shot(t, '$name/s40-chosen');
      await t.scrollUntilVisible(find.textContaining('New, '), -120, scrollable: list);
      await t.tap(find.textContaining('New, '));
      await shot(t, '$name/s40-new');
      await t.tap(find.textContaining('+ ICU sheet'));
      await t.pumpAndSettle();
      final r = answer()! as CaseRecord;
      expect(r.data['creatinine'], 1.4);
      expect(r.data['weight_kg'], 80);
      expect(r.unverified, containsAll(['creatinine', 'platelets', '_icu']));
      expect(r.unverified, isNot(contains('lvef')));
    });

    testWidgets('$name: pasted from Claude, a known patient, the wrong patient', (t) async {
      final p = TestPatients([_record()]);
      await openScreen(t, TestServices(p), const ImportScreen(person: boss), size: size, text: text);
      await t.scrollUntilVisible(find.text('Read'), 120, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('Read'));
      await shot(t, '$name/import-paste');
      await openScreen(t, TestServices(p), ImportScreen(person: boss, preparsed: _file({'mrn': 'MR-1', 'lvef': 55}), scanImages: const []),
          size: size, text: text);
      expect(find.textContaining('already in CardioReg'), findsOneWidget);
      await shot(t, '$name/import-known');
      await openScreen(t, TestServices(p),
          ImportScreen(person: boss, target: p.records.single, preparsed: _file({'mrn': 'MR-2', 'lvef': 55}, problems: ['Age could not be read.'])),
          size: size, text: text);
      expect(find.textContaining('does not match'), findsOneWidget);
      await shot(t, '$name/import-wrong-patient');
    });
  }
}
