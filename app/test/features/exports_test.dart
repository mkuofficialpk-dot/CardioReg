// Exports: the rules without any screen, then the screen on three devices.

import 'dart:convert';
import 'dart:typed_data';

import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/features/exports/exports_model.dart';
import 'package:cardioreg/features/exports/exports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/records.dart';
import 'screen_test_kit.dart';

CaseRecord _case(int n, String surgery, {Person by = boss}) =>
    CaseRecord('c$n', cabg(mrn: 'MR-$n', name: 'Test Name $n', surgery: surgery, surgeon: by.name), {}, '2026-10-01', '2026-10-01', by.name, by.name);

void main() {
  setUpAll(() async {
    loadFields();
    await loadFonts();
  });

  final records = [_case(3, '2026-11-20'), _case(1, '2026-09-01'), _case(2, '2026-10-10', by: registrar)];

  group('model', () {
    late TestAudit audit;
    Future<ExportsModel> model({List<CaseRecord>? group, TestPatients? patients}) async {
      final m = ExportsModel(patients ?? TestPatients(records), audit, boss,
          group: group, unitName: () async => 'Test Unit', now: () => DateTime(2026, 12, 24));
      await m.load();
      return m;
    }

    Future<String> csv(ExportsModel m) async {
      m.setFormat(ExportFormat.csv);
      late Uint8List bytes;
      await m.export((b, _) async {
        bytes = b;
        return true;
      });
      return utf8.decode(bytes);
    }

    setUp(() => audit = TestAudit());

    test('dates and "only my cases" choose the operations, oldest first', () async {
      final m = await model();
      expect([for (final r in m.chosen) r.id], ['c1', 'c2', 'c3']);
      m.setOnlyMine(true);
      expect([for (final r in m.chosen) r.id], ['c1', 'c3']);
      m
        ..setFrom(DateTime(2026, 9, 1))
        ..setTo(DateTime(2026, 11, 19));
      expect([for (final r in m.chosen) r.id], ['c1']);
    });

    test('names are shown only in the case log, unless someone asks for them', () async {
      final m = await model();
      expect(await csv(m), contains('Test Name 1'));
      for (final kind in [ExportKind.full, ExportKind.columns, ExportKind.icu]) {
        m.choose(kind);
        expect(m.hideNames, isTrue, reason: kind.title);
        if (kind == ExportKind.columns) m.setColumns(['name', 'mrn', 'phone', 'age']);
        final file = await csv(m);
        for (final secret in ['Test Name', 'MR-1', '0300-0000000']) {
          expect(file, isNot(contains(secret)), reason: kind.title);
        }
      }
      expect(m.fileName, contains('-anonymous'));
      m.choose(ExportKind.log);
      expect(m.hideNames, isFalse);
    });

    test('choosing the same kind again keeps the choice about names', () async {
      final m = await model()
        ..setHideNames(true)
        ..choose(ExportKind.log);
      expect(m.hideNames, isTrue);
    });

    test('PDF is only for the case log', () async {
      final m = await model()
        ..setFormat(ExportFormat.pdf)
        ..choose(ExportKind.full);
      expect(m.format, ExportFormat.excel);
      expect(m.formats, isNot(contains(ExportFormat.pdf)));
    });

    test('every file that left is in the audit log; one that did not is not', () async {
      final m = await model();
      expect(await m.export((_, __) async => false), isNull);
      expect(audit.lines, isEmpty);
      expect(await m.export((_, __) async => true), 'CardioReg-case-log-2026-12-24.xlsx');
      expect(audit.lines.single, contains('Case log · Excel · 3 records · All dates'));
      await expectLater(m.export((_, __) async => throw StateError('full')), throwsStateError);
      expect(m.busy, isFalse);
    });

    test('a group from Explore stays as it is', () async {
      final m = await model(group: [records.first]);
      expect(m.fixed, isTrue);
      expect(m.chosen.single.id, 'c3');
    });

    test('a failed read can be tried again', () async {
      final p = TestPatients(records)..broken = true;
      final m = await model(patients: p);
      expect(m.failed, isTrue);
      p.broken = false;
      await m.load();
      expect(m.chosen, hasLength(3));
    });
  });

  for (final (name, size, text) in devices) {
    testWidgets('$name: exports', (t) async {
      await openScreen(t, TestServices(TestPatients(records)), const ExportsScreen(person: boss), size: size, text: text);
      await shot(t, '$name/export-top');
      final list = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text('Columns I choose'), 120, scrollable: list);
      await t.ensureVisible(find.text('Columns I choose'));
      await t.pumpAndSettle();
      await t.tap(find.text('Columns I choose'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Columns'), 120, scrollable: list);
      await t.ensureVisible(find.text('Columns'));
      await t.pumpAndSettle();
      await t.tap(find.text('Columns'));
      await shot(t, '$name/export-columns');
      await t.tap(find.textContaining('Use '));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('CSV'), 120, scrollable: list);
      await shot(t, '$name/export-end');
      expect(find.textContaining('3 operations'), findsOneWidget);
    });
  }

  testWidgets('buttons are big enough and named', (t) async {
    final semantics = t.ensureSemantics();
    await openScreen(t, TestServices(TestPatients(records)), const ExportsScreen(person: boss), size: const Size(390, 806));
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(t, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });
}
