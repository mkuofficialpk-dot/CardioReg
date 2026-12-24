// The Patients tab: its rules with a pretend list, and the screen on a phone, a small phone and a tablet.
// To save pictures:  flutter test test/features/patients_test.dart --dart-define=SHOTS=/some/folder

import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/features/patients/patients_model.dart';
import 'package:cardioreg/features/patients/patients_screen.dart';
import 'package:cardioreg/widgets/common.dart';
import 'package:cardioreg/widgets/floating_dock.dart';
import 'package:cardioreg/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screen_test_kit.dart';

const _boss = Person('p1', 'Dr. Surgeon One', Roles.consultant);

class _Patients extends TestPatients {
  _Patients([super.records]);
  @override
  final ValueNotifier<int> changes = ValueNotifier(0);
  @override
  Future<void> restore(CaseRecord record, Person by) async => records.add(record);
}

String _ago(int days) => isoDate(DateTime.now().subtract(Duration(days: days)));

CaseRecord _r(String id, String name, {String procedure = 'Isolated CABG', int? days, Set<String> check = const {}, Map<String, Object?> more = const {}}) =>
    CaseRecord(id, {
      'mrn': id,
      'name': name,
      'age': 61,
      'sex': 'Male',
      'procedure_category': procedure,
      if (days != null) 'surgery_date': _ago(days),
      ...more,
    }, {...check}, '', '', _boss.name, _boss.name);

List<CaseRecord> _some() => [
      _r('10398', 'Test Unchecked', days: 2, check: {'age', 'sex'}, more: {'euroscore2': 1.84}),
      _r('10412', 'Test Draft', procedure: 'CABG + Valve'),
      _r('10290', 'Test Overdue', procedure: 'Isolated Valve', days: 60, more: {'discharge_status': 'Alive'}),
      _r('10355', 'Test Complete', days: 5, more: {'discharge_status': 'Alive', 'surgeon': 'Dr. Bashir'}),
      _r('10341', '', days: 6, more: {'discharge_status': 'Alive', 'procedure_details': 'OPCAB x3'}),
      for (var i = 0; i < 9; i++) _r('102$i', 'Test Older $i', days: 10 + i, more: {'discharge_status': 'Alive', 'euroscore2': 2.1}),
    ];

void main() {
  setUpAll(loadFonts);

  PatientsModel model(_Patients p, {DateTime? backup}) => PatientsModel(p, _boss, lastBackup: () async => backup, settle: Duration.zero);

  group('model', () {
    test('filters, every word of the search, and the number on the tab', () async {
      final m = model(_Patients(_some()));
      expect(m.loading, isTrue);
      await m.load();
      expect((m.total, m.toCheck), (14, 1));
      m.show(PatientFilter.followup);
      expect([for (final r in m.shown) r.name], ['Test Overdue']);
      m.show(PatientFilter.valve);
      expect(m.shown, hasLength(2));
      m.showOnly(PatientFilter.all);
      m.search('bashir complete');
      expect([for (final r in m.shown) r.name], ['Test Complete']);
      m.search('opcab');
      expect(m.shown.single.mrn, '10341');
      expect(m.narrowed, isTrue);
    });

    test('actions are found by the words people type', () async {
      final m = model(_Patients(_some()));
      m.search('b');
      expect(m.actions, isEmpty);
      m.search('ba');
      expect(m.actions, [HomeAction.backup, HomeAction.restore]);
      m.search('Excel');
      expect(m.actions, [HomeAction.export]);
      m.search('late');
      expect(m.actions, [HomeAction.showDue]);
    });

    test('a failed read keeps the list; the first failure says so and can be tried again', () async {
      final p = _Patients(_some())..broken = true;
      final m = model(p);
      await m.load();
      expect(m.failed, isTrue);
      p.broken = false;
      await m.load();
      expect((m.failed, m.total), (false, 14));
      p.broken = true;
      await m.load();
      expect((m.failed, m.total), (false, 14));
    });

    test('a change is read once things settle; a deleted record comes back', () async {
      final p = _Patients(_some());
      final m = model(p);
      await m.load();
      final gone = p.records.removeAt(0);
      p.changes.value++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(m.total, 13);
      await m.undoDelete(gone);
      expect(m.total, 14);
    });
  });

  for (final (name, size, text) in devices) {
    group(name, () {
      final phone = size.width < 700;
      Future<(PatientsModel, List<String>)> open(WidgetTester t, _Patients p, {DateTime? backup, bool compact = false}) async {
        final m = model(p, backup: backup);
        addTearDown(m.dispose);
        final went = <String>[];
        await m.load();
        Widget page(bool mini) => PatientsScreen(person: _boss, model: m, compact: mini, onSettings: () => went.add('settings'));
        await openScreen(
            t,
            TestServices(p),
            phone
                ? Scaffold(
                    extendBody: true,
                    body: SafeArea(bottom: false, child: page(compact)),
                    bottomNavigationBar: FloatingDock(index: 0, onSelect: (_) {}, mini: compact, onExpand: () {}, badge: m.toCheck))
                : Scaffold(
                    body: Row(children: [
                    SideDock(index: 0, onSelect: (_) {}, badge: m.toCheck, person: _boss, onLock: () => went.add('lock')),
                    Expanded(child: page(false)),
                  ])),
            size: size,
            text: text);
        return (m, went);
      }

      testWidgets('the list, a filter, a search with actions, and nothing found', (t) async {
        final (m, went) = await open(t, _Patients(_some()), backup: DateTime.now());
        expect(find.text('14 patients'), findsOneWidget);
        expect(find.text('2 to check'), findsOneWidget);
        await shot(t, 'patients-$name');
        await t.scrollUntilVisible(find.text('No name yet'), 120, scrollable: find.byType(Scrollable).first);
        await t.scrollUntilVisible(find.byType(TextField), -200, scrollable: find.byType(Scrollable).first);
        final due = find.widgetWithText(KitPill, 'Follow-up due');
        await t.ensureVisible(due);
        await t.pumpAndSettle();
        await t.tap(due);
        await t.pumpAndSettle();
        expect(find.text('Test Overdue'), findsOneWidget);
        expect(find.text('Test Draft'), findsNothing);
        await t.ensureVisible(find.widgetWithText(KitPill, 'All'));
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(KitPill, 'All'));
        await t.enterText(find.byType(TextField), 'ba');
        await t.pumpAndSettle();
        expect(find.text('Test Complete'), findsOneWidget, reason: 'by its surgeon');
        await shot(t, 'patients-search-$name');
        await t.ensureVisible(find.text('Backup and restore'));
        await t.tap(find.text('Backup and restore'));
        expect(went, ['settings']);
        await t.enterText(find.byType(TextField), 'Rahim');
        await t.pumpAndSettle();
        expect(find.text('Nothing for “Rahim”.'), findsOneWidget);
        await shot(t, 'patients-none-$name');
        await t.ensureVisible(find.text('Show all patients'));
        await t.tap(find.text('Show all patients'));
        await t.pumpAndSettle();
        expect(m.shown, hasLength(14));
        expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      });

      testWidgets('no backup: said once, Later sends it away; the small button beside shrunk tabs', (t) async {
        await open(t, _Patients(_some()), compact: phone);
        expect(find.text('Records are not backed up'), findsOneWidget);
        await shot(t, 'patients-backup-$name');
        await t.tap(find.text('Later'));
        await t.pumpAndSettle();
        expect(find.text('Records are not backed up'), findsNothing);
      });

      testWidgets('a new device', (t) async {
        await open(t, _Patients());
        expect(find.text('Add your first patient'), findsOneWidget);
        expect(find.text('Restore from a backup'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        await shot(t, 'patients-first-$name');
      });
    });
  }
}
