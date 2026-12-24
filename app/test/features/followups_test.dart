// Follow-ups: the rules without any screen, then the screen itself on a phone and a tablet.
// To save pictures:  flutter test test/features/followups_test.dart --dart-define=SHOTS=/some/folder

import 'dart:io';
import 'dart:ui' as ui;

import 'package:cardioreg/app/services.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/features/followups/followups_model.dart';
import 'package:cardioreg/features/followups/followups_screen.dart';
import 'package:cardioreg/theme.dart';
import 'package:cardioreg/widgets/common.dart' show isoDate;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/records.dart';

const _shots = String.fromEnvironment('SHOTS');

class _Patients extends Fake implements PatientRepository {
  _Patients(this.records);
  List<CaseRecord> records;
  bool broken = false;
  @override
  Future<List<CaseRecord>> all(Person viewer) async => broken ? throw StateError('disk') : records.where(viewer.canSee).toList();
  @override
  Future<void> restore(CaseRecord record, Person by) async => records = [...records, record];
}

/// Only what this screen may need; using anything else fails the test.
class _Services extends Fake implements AppServices {
  _Services(this.patients);
  @override
  final PatientRepository patients;
}

CaseRecord _operated(int daysAgo, String name, {DateTime? today, Map<String, Object?> more = const {}, String by = 'x'}) {
  final day = (today ?? DateTime.now()).subtract(Duration(days: daysAgo));
  return CaseRecord(name, {...cabg(mrn: 'MR-$daysAgo', name: name, surgery: isoDate(day)), ...more}, {}, '', '', by, by);
}

void main() {
  setUpAll(() async {
    loadFields();
    final fonts = '${File(Platform.resolvedExecutable).parent.parent.parent.parent.path}/artifacts/material_fonts';
    if (!Directory(fonts).existsSync()) return;
    Future<ByteData> read(String f) async => ByteData.sublistView(await File('$fonts/$f').readAsBytes());
    await (FontLoader('Roboto')..addFont(read('Roboto-Regular.ttf'))..addFont(read('Roboto-Medium.ttf'))..addFont(read('Roboto-Bold.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(read('MaterialIcons-Regular.otf'))).load();
  });

  group('model', () {
    final noon = DateTime(2026, 12, 24, 12);
    FollowupsModel model(List<CaseRecord> r, {Person person = boss}) => FollowupsModel(_Patients(r), person, now: () => noon);
    CaseRecord op(int daysAgo, String name, {Map<String, Object?> more = const {}, String by = 'x'}) =>
        _operated(daysAgo, name, today: DateTime(2026, 12, 24), more: more, by: by);

    test('sorts patients into late, this week and later, soonest first', () async {
      final m = model([op(10, 'later'), op(23, 'in 7'), op(22, 'in 8'), op(31, 'yesterday'), op(30, 'today'), op(60, 'very late')]);
      await m.load();
      expect({for (final g in FollowupGroup.values) g.name: [for (final i in m.of(g)) '${i.record.name} ${i.daysLeft}']}, {
        'overdue': ['very late -30', 'yesterday -1'],
        'week': ['today 0', 'in 7 7'],
        'later': ['in 8 8', 'later 20'],
      });
      expect(m.selected, FollowupGroup.overdue);
    });
    test('a visit moves the patient on; those who died are not called', () async {
      final m = model([
        op(40, 'seen', more: {'last_followup': '2026-12-20'}),
        op(40, 'died here', more: {'discharge_status': 'Dead'}),
        op(40, 'died later', more: {'late_death': 'Yes'}),
      ]);
      await m.load();
      expect([m.of(FollowupGroup.overdue).length, m.of(FollowupGroup.week).length], [0, 0]);
      expect(m.of(FollowupGroup.later).single.due.label, '6-month review');
    });
    test('opens on the first group with someone in it, and keeps the chosen one', () async {
      final m = model([op(28, 'soon')]);
      await m.load();
      expect(m.selected, FollowupGroup.week);
      m.select(FollowupGroup.later);
      await m.load();
      expect(m.selected, FollowupGroup.later);
    });
    test('a registrar sees only their own', () async {
      final m = model([op(40, 'mine', by: registrar.name), op(40, 'not mine')], person: registrar);
      await m.load();
      expect(m.of(FollowupGroup.overdue).single.record.name, 'mine');
    });
    test('a failed read is said, and can be tried again', () async {
      final data = _Patients([op(40, 'a')])..broken = true;
      final m = FollowupsModel(data, boss, now: () => noon);
      await m.load();
      expect((m.failed, m.loading), (true, false));
      data.broken = false;
      await m.load();
      expect((m.failed, m.of(FollowupGroup.overdue).length), (false, 1));
    });
    test('closing the screen while it loads is harmless', () async {
      final m = model([op(40, 'a')]);
      final loading = m.load();
      m.dispose();
      await loading;
    });
  });

  group('screen', () {
    final records = [
      _operated(395, 'Test Patient With A Rather Long Family Name', more: {'last_followup': isoDate(DateTime.now().subtract(const Duration(days: 200)))}),
      _operated(44, 'Test Bilal', more: {'procedure_category': 'Isolated valve'}),
      _operated(31, 'Test Chand', more: {'phone': ''}),
      _operated(30, 'Test Dua'),
      _operated(27, 'Test Ehsan'),
      for (var i = 0; i < 40; i++) _operated(20 - i % 15, 'Test Later $i'),
    ];

    Future<_Patients> open(WidgetTester t, Size size, {List<CaseRecord>? list, double text = 1, bool broken = false}) async {
      t.view
        ..physicalSize = size * 2
        ..devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final data = _Patients(list ?? records)..broken = broken;
      await t.pumpWidget(AppScope(
        services: _Services(data),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
              child: RepaintBoundary(key: const ValueKey('shot'), child: child)),
          home: const FollowupsScreen(person: boss),
        ),
      ));
      await t.pumpAndSettle();
      return data;
    }

    Future<void> shot(WidgetTester t, String name) async {
      expect(t.takeException(), isNull);
      if (_shots.isEmpty) return;
      final box = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      await t.runAsync(() async {
        final image = await box.toImage(pixelRatio: 1.5);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    testWidgets('phone', (t) async {
      await open(t, const Size(390, 844));
      expect(find.text('Overdue · 3'), findsOneWidget);
      expect(find.textContaining('1 day late'), findsOneWidget);
      expect(find.byTooltip('Call Test Bilal'), findsOneWidget);
      expect(find.byTooltip('Call Test Chand'), findsNothing);
      await shot(t, 'phone-overdue');
      await t.tap(find.text('This week · 2'));
      await t.pumpAndSettle();
      expect(find.textContaining('Due today'), findsOneWidget);
      await shot(t, 'phone-week');
      await t.tap(find.text('Later · 40'));
      await t.pumpAndSettle();
      await shot(t, 'phone-later');
      expect(find.text('Test Bilal'), findsNothing);
      // The end of a long list and the note under it can be reached.
      await t.scrollUntilVisible(find.textContaining('Reviews are due 30 days'), 600, scrollable: find.byType(Scrollable).last);
    });
    testWidgets('small phone with large letters', (t) async {
      await open(t, const Size(360, 640), text: 1.6);
      await shot(t, 'phone-large-text');
    });
    testWidgets('tablet: all three side by side', (t) async {
      await open(t, const Size(1280, 800));
      for (final n in ['Overdue · 3', 'This week · 2', 'Later · 40', 'Test Bilal', 'Test Dua']) {
        expect(find.text(n), findsOneWidget, reason: n);
      }
      await shot(t, 'tablet');
    });
    testWidgets('tablet upright', (t) async {
      await open(t, const Size(800, 1280));
      await shot(t, 'tablet-upright');
    });
    testWidgets('nobody yet', (t) async {
      await open(t, const Size(390, 844), list: []);
      expect(find.textContaining('No later follow-ups yet'), findsOneWidget);
      await shot(t, 'phone-empty');
    });
    testWidgets('a failed read offers to try again', (t) async {
      final data = await open(t, const Size(390, 844), broken: true);
      data.broken = false;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text('Overdue · 3'), findsOneWidget);
    });
    testWidgets('buttons are big enough and named', (t) async {
      final semantics = t.ensureSemantics();
      await open(t, const Size(390, 844));
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  });
}
