import 'package:cardioreg/calc/syntax.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/features/case_summary/case_summary_model.dart';
import 'package:cardioreg/features/case_summary/case_summary_screen.dart';
import 'package:cardioreg/features/syntax/syntax_model.dart';
import 'package:cardioreg/features/syntax/syntax_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/records.dart';
import 'screen_test_kit.dart';

CaseRecord _record() => CaseRecord(
      'case-0001-long-id',
      {
        ...cabg(),
        'dominance': 'Right',
        'syntax_diffuse': 1,
        'syntax': [
          Lesion(segs: ['6', '7'], bifurcation: 'D').toJson(),
          Lesion(segs: ['12a'], longer20mm: true).toJson(),
          Lesion(segs: ['2'], totalOcclusion: true, olderThan3Months: true, bluntStump: true, bridging: true).toJson(),
        ],
      },
      {'height_cm', 'weight_kg'},
      '2026-12-01T00:00:00Z',
      '2026-12-01T00:00:00Z',
      boss.name,
      boss.name,
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    loadFields();
    await loadFonts();
  });
  setUp(() => FlutterSecureStorage.setMockInitialValues({'unit_name': 'Test Unit'}));

  group('SYNTAX model', () {
    test('starts from the record and never writes to it', () {
      final r = _record(), before = '${r.data}';
      final m = SyntaxModel(record: r);
      // 2 × (3.5 + 2.5) + 2, 2 × 1 + 1, 5 × 1 + 3, and one diffuse segment.
      expect([for (final l in m.lesions) m.scoreOf(l)], [14, 3, 8]);
      expect([m.total, m.category, m.changed], [26, 'Intermediate, 23 to 32', false]);
      m
        ..openLesion(m.lesions.first)
        ..edit((l) => l.calcified = true)
        ..toggleSegment('8');
      expect([m.total, m.changed], [30, true]);
      expect('${r.data}', before);
    });

    test('a lesion without segments does not count and is not kept', () {
      final m = SyntaxModel()..newLesion();
      expect([m.lesions, m.category, m.choosing], [isEmpty, null, true]);
      m
        ..toggleSegment('5')
        ..close();
      expect([m.total, m.category], [10, 'Low, up to 22']);
      m
        ..openLesion(m.lesions.single)
        ..toggleSegment('5')
        ..close();
      expect([m.lesions, m.result.lesions, m.total], [isEmpty, isEmpty, 0]);
    });

    test('undo goes back step by step; choosing the same again is no step', () {
      final m = SyntaxModel(record: _record());
      m
        ..openLesion(m.lesions[1])
        ..edit((l) => l.bifurcation = '');
      expect(m.canUndo, isFalse);
      m
        ..edit((l) => l.thrombus = true)
        ..setLeftDominant(true)
        ..removeOpen();
      expect([m.lesions.length, m.open], [2, null]);
      m.undo();
      expect([m.lesions.length, m.openNumber, m.open!.thrombus], [3, 2, true]);
      m
        ..undo()
        ..undo();
      expect([m.leftDominant, m.total, m.changed], [false, 26, false]);
      m.clear();
      expect([m.total, m.diffuse, m.category], [0, 0, null]);
      m.undo();
      expect(m.total, 26);
    });

    test('says which segments the other dominance does not have', () {
      final m = SyntaxModel(record: _record())..setLeftDominant(true);
      expect(m.notCounted(m.lesions[2]), ['RCA mid']);
      expect(m.notCounted(m.lesions[0]), isEmpty);
    });
  });

  group('summary model', () {
    test('hides the name in the file, its name and the audit log', () async {
      final audit = TestAudit(), m = CaseSummaryModel(_record(), boss, audit);
      expect([m.fileName, m.unchecked], ['CardioReg-summary-TEST-0001.pdf', 2]);
      expect(await m.send('printed', (_, __) async => true), isTrue);
      m.setHideNames(true);
      String? sent;
      expect(await m.send('shared', (b, name) async => (sent = b.isEmpty ? null : name) != null), isTrue);
      expect(sent, 'CardioReg-summary-anonymous.pdf');
      expect(audit.lines, ['case summary printed case-0001-long-id TEST-0001', 'case summary shared case-0001-long-id names hidden']);
      m.dispose();
    });

    test('nothing in the audit log when it did not go out', () async {
      final audit = TestAudit(), m = CaseSummaryModel(_record(), boss, audit);
      expect(await m.send('printed', (_, __) async => false), isFalse);
      expect(await m.send('printed', (_, __) async => throw StateError('printer')), isNull);
      expect([audit.lines, m.busy], [isEmpty, false]);
      m.dispose();
    });
  });

  for (final (name, size, text) in devices) {
    group(name, () {
      final phone = name != 'tablet';
      Future<void> tap(WidgetTester t, Finder f) async {
        await t.ensureVisible(f.first);
        await t.pumpAndSettle();
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      testWidgets('score from a record', (t) async {
        SyntaxResult? saved;
        final m = SyntaxModel(record: _record());
        await openScreen(t, TestServices(TestPatients()), SyntaxScreen(model: m, onSave: (r) => saved = r), size: size, text: text);
        await shot(t, '$name-syntax');
        await tap(t, find.text('LAD proximal, LAD mid'));
        await shot(t, '$name-lesion');
        await tap(t, find.text('Total occlusion').last);
        await shot(t, '$name-occlusion');
        await tap(t, find.byTooltip('Undo'));
        if (phone) {
          await t.drag(find.byType(Scrollable).first, const Offset(0, 1500));
          await t.pumpAndSettle();
          await tap(t, find.text('Change'));
          await shot(t, '$name-segments');
        }
        await tap(t, find.text('LAD apical'));
        if (phone) {
          await tap(t, find.text('Done, 3 segments'));
          await tap(t, find.byTooltip('Back'));
        }
        expect(m.total, 28);
        // Leaving with changes asks first.
        await tap(t, find.byTooltip('Back'));
        await shot(t, '$name-leave');
        await tap(t, find.text('Stay here'));
        await tap(t, find.text('Save to record'));
        expect([saved!.score, saved!.lesions.length, saved!.diffuse, saved!.leftDominant], [28, 3, 1, false]);
      });

      testWidgets('quick calculator', (t) async {
        final m = SyntaxModel();
        await openScreen(t, TestServices(TestPatients()), Scaffold(body: SafeArea(child: SyntaxScreen(model: m))), size: size, text: text);
        await shot(t, '$name-calculator');
        await tap(t, find.text('New lesion'));
        await shot(t, '$name-new-lesion');
        await tap(t, find.text('RCA'));
        await tap(t, find.text('RCA proximal'));
        if (phone) {
          await tap(t, find.text('Done, 1 segment'));
          await tap(t, find.byTooltip('Back'));
        }
        expect(m.total, 2);
        await tap(t, find.text('Left').first);
        await tap(t, find.text('RCA proximal').first);
        await shot(t, '$name-not-counted');
        expect(find.textContaining('not count when the left side'), findsOneWidget);
        if (phone) await t.scrollUntilVisible(find.text('Remove lesion'), 200, scrollable: find.byType(Scrollable).first);
        await tap(t, phone ? find.text('Remove lesion') : find.byTooltip('Remove lesion'));
        expect([m.lesions, m.open], [isEmpty, null]);
        await tap(t, find.byTooltip('Undo'));
        await tap(t, find.byTooltip('More'));
        await tap(t, find.text('Clear all lesions'));
        expect(m.lesions, isEmpty);
      });

      testWidgets('case summary', (t) async {
        const channel = MethodChannel('net.nfet.printing');
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async => c.method == 'printingInfo' ? <String, dynamic>{} : 1);
        addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
        final audit = TestAudit();
        final m = CaseSummaryModel(_record(), boss, audit);
        await t.runAsync(m.pdf);
        await openScreen(t, TestServices(TestPatients(), audit), CaseSummaryScreen(model: m), size: size, text: text);
        await tap(t, find.text('Leave out values not checked'));
        expect(m.onlyChecked, isTrue);
        await shot(t, '$name-summary');
        expect([find.text('Print'), find.text('Share PDF')].map((f) => f.evaluate().length), [1, 1]);
      });
    });
  }
}
