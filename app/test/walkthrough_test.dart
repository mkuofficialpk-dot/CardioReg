// Walks through every main screen on a phone and a tablet, like a user, on a real database with made-up patients.
// To keep all the words each screen shows (to compare before and after a change):
//   flutter test test/walkthrough_test.dart --dart-define=WORDS=/some/file.txt

import 'dart:io';


import 'package:cardioreg/app/services.dart';
import 'package:cardioreg/app/session.dart';
import 'package:cardioreg/data/store.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/fields.dart';
import 'package:cardioreg/main.dart';
import 'package:cardioreg/theme.dart';
import 'package:cardioreg/widgets/common.dart' show isoDate;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'data/records.dart';

const _file = String.fromEnvironment('WORDS');

/// The app's theme. Its button labels name no font, and tests would draw those in one twice as wide.
ThemeData _theme() {
  final t = buildTheme();
  ButtonStyle roboto(ButtonStyle s) => s.copyWith(textStyle: WidgetStatePropertyAll(s.textStyle!.resolve({})!.copyWith(fontFamily: 'Roboto')));
  return t.copyWith(
    filledButtonTheme: FilledButtonThemeData(style: roboto(t.filledButtonTheme.style!)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: roboto(t.outlinedButtonTheme.style!)),
    textButtonTheme: TextButtonThemeData(style: roboto(t.textButtonTheme.style!)),
  );
}

void main() {
  final words = StringBuffer();

  setUpAll(() async {
    loadFields();
    final fonts = '${File(Platform.resolvedExecutable).parent.parent.parent.parent.path}/artifacts/material_fonts';
    if (!Directory(fonts).existsSync()) return;
    Future<ByteData> read(String f) async => ByteData.sublistView(await File('$fonts/$f').readAsBytes());
    await (FontLoader('Roboto')..addFont(read('Roboto-Regular.ttf'))..addFont(read('Roboto-Bold.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(read('MaterialIcons-Regular.otf'))).load();
  });
  tearDownAll(() {
    if (_file.isNotEmpty) File(_file).writeAsStringSync('$words');
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 150));
    }
  }

  Future<Store> start(WidgetTester t, Size size, Person person, String name) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // A debug-only hint about ripples on a few older rows; the released app draws them the same.
    final report = FlutterError.onError!;
    FlutterError.onError = (d) => d.exceptionAsString().contains('ink splashes may be invisible') ? null : report(d);
    addTearDown(() => FlutterError.onError = report);
    FlutterSecureStorage.setMockInitialValues({'last_backup': DateTime.now().toIso8601String(), 'unit_name': 'Test Unit'});
    final store = (await t.runAsync(() async {
      final s = Store.on(await openPlain(sameIsolate: true));
      String ago(int days) => isoDate(DateTime.now().subtract(Duration(days: days)));
      await s.create(cabg(mrn: 'T-1', name: 'Test Overdue', surgery: ago(60)), boss);
      await s.create(cabg(mrn: 'T-2', name: 'Test Soon', surgery: ago(27), surgeon: registrar.name), boss);
      await s.create(cabg(mrn: 'T-3', name: 'Test Later', surgery: ago(10)), registrar);
      final check = await s.create({...cabg(mrn: 'T-4', name: 'Test Unchecked', surgery: ago(3))..remove('discharge_status')}, boss);
      check.unverified.add('age');
      await s.save(check, boss);
      final bin = await s.create(cabg(mrn: 'T-5', name: 'Test Deleted'), boss);
      await s.delete(bin, boss);
      await s.saveCohort('Test group', '{"all":true,"rules":[]}', boss);
      return s;
    }))!;
    await t.pumpWidget(AppScope(
        services: AppServices.local(store), child: MaterialApp(theme: _theme(), navigatorKey: navKey, home: Shell(person: person))));
    await settle(t);
    words.writeln('######## $name');
    return store;
  }

  void note(WidgetTester t, String screen) {
    expect(t.takeException(), isNull, reason: screen);
    words.writeln('== $screen');
    for (final e in find.byType(RichText).evaluate()) {
      final text = (e.widget as RichText).text.toPlainText();
      // Icons are drawn as letters of a private range.
      if (text.trim().isNotEmpty && text.codeUnitAt(0) < 0xE000) words.writeln(text.replaceAll('\n', ' / '));
    }
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f.first);
    await t.pump();
    await t.tap(f.first, warnIfMissed: false);
    await settle(t);
  }

  Future<void> back(WidgetTester t) async {
    navKey.currentState!.pop();
    await settle(t);
  }

  for (final (name, size) in const [('phone', Size(400, 860)), ('tablet', Size(1280, 800))]) {
    for (final person in const [boss, registrar, clerk]) {
      testWidgets('$name, ${person.role}', (t) async {
        final phone = name == 'phone';
        final store = await start(t, size, person, '$name ${person.role}');
        final sees = person.role == Roles.registrar ? {'Test Soon', 'Test Later'} : {'Test Overdue', 'Test Soon', 'Test Later', 'Test Unchecked'};
        note(t, 'patients');
        for (final n in ['Test Overdue', 'Test Soon', 'Test Later', 'Test Unchecked', 'Test Deleted']) {
          expect(find.text(n), sees.contains(n) ? findsOneWidget : findsNothing, reason: n);
        }

        // Search and filters.
        await t.enterText(find.byType(TextField).first, 'soon');
        await settle(t);
        expect(find.text('Test Soon'), findsOneWidget);
        expect(find.text('Test Later'), findsNothing);
        await t.enterText(find.byType(TextField).first, 'export');
        await settle(t);
        note(t, 'search for an action');
        await t.enterText(find.byType(TextField).first, '');
        await settle(t);

        // Follow-ups.
        await tap(t, phone ? find.byTooltip(RegExp('^Follow-ups')) : find.text('Follow-ups'));
        note(t, 'follow-ups');
        if (person != registrar) expect(find.text('Test Overdue'), findsOneWidget);
        await tap(t, find.textContaining('This week'));
        expect(find.text('Test Soon'), findsOneWidget);
        note(t, 'follow-ups this week');
        await tap(t, find.textContaining('Later ·'));
        note(t, 'follow-ups later');
        expect(find.text('Test Later'), findsOneWidget);
        await tap(t, find.text('Test Later'));
        note(t, 'record from follow-ups');
        await back(t);
        await back(t);

        // Exports.
        await tap(t, phone ? find.byTooltip('Export') : find.text('Export'));
        note(t, 'exports');
        await back(t);

        // New patient: an old number, then one another surgeon registered, then a new one.
        await tap(t, find.text('New patient'));
        note(t, 'new patient');
        await t.enterText(find.byType(TextField).first, 't-1');
        await settle(t);
        note(t, 'new patient, known number');
        if (person == registrar) {
          expect(find.textContaining('registered by another surgeon'), findsOneWidget);
          expect(find.textContaining('Test Overdue'), findsNothing);
        } else {
          expect(find.textContaining('Already in CardioReg'), findsOneWidget);
        }
        await t.enterText(find.byType(TextField).first, 'T-9');
        await settle(t);
        await tap(t, find.text('Continue'));
        note(t, 'the new record');
        expect(await t.runAsync(() async => (await store.byMrn('T-9')).single.createdBy), person.name);

        // Type a value: it saves by itself.
        if (phone) await tap(t, find.text('Patient details'));
        await t.enterText(find.descendant(of: find.byKey(const ValueKey('name')), matching: find.byType(TextField)), 'Test Nine');
        await t.pump(const Duration(milliseconds: 700));
        await settle(t);
        expect(await t.runAsync(() async => (await store.byMrn('T-9')).single.name), 'Test Nine');

        // Delete it, then undo.
        await tap(t, find.byTooltip('More'));
        note(t, 'record menu');
        final delete = find.text('Delete record');
        expect(delete, person == clerk ? findsNothing : findsOneWidget);
        if (person != clerk) {
          await tap(t, delete);
          await tap(t, find.widgetWithText(FilledButton, 'Delete record'));
          expect(find.text('Record deleted'), findsOneWidget);
          expect(await t.runAsync(() => store.byMrn('T-9')), isEmpty);
          await tap(t, find.text('Undo'));
          expect(await t.runAsync(() => store.byMrn('T-9')), hasLength(1));
        } else {
          await back(t);
          await back(t);
        }

        // Every section of a record.
        await tap(t, find.text('Test Later'));
        for (final s in Fields.sections) {
          final f = find.text(s.title);
          if (f.evaluate().isEmpty) continue;
          await tap(t, f);
          note(t, 'record, ${s.id}');
          if (phone) await tap(t, find.byTooltip('Back'));
        }
        await back(t);

        // The other tabs.
        Future<void> tab(String label) async {
          // The phone's bar shrinks to one round button while scrolling.
          final small = find.bySemanticsLabel(RegExp('^Show tabs'));
          if (small.evaluate().isNotEmpty) await tap(t, small);
          await tap(t, find.text(label));
        }

        await tab('Explore');
        note(t, 'explore');
        await tap(t, find.textContaining(RegExp(r'^Analyse \d')));
        for (final x in ['Describe', 'Compare', 'Outcomes', 'Trends', 'Risk check']) {
          await tap(t, find.text(x));
          note(t, 'explore $x');
        }
        await tap(t, find.byTooltip('Back'));
        await tap(t, find.textContaining('Data quality'));
        note(t, 'explore quality');
        await tap(t, find.byTooltip('Back'));
        await tap(t, find.text('Test group'));
        note(t, 'explore, a saved group');
        await tab('Scores');
        note(t, 'syntax calculator');
        await tab('Settings');
        for (final x in ['Backup and restore', 'Recently deleted', 'Claude Reader setup', 'Team', 'Security and audit log', 'ICU drugs', 'Help', 'Storage and about']) {
          await tap(t, find.text(x));
          note(t, 'settings $x');
          if (x == 'Recently deleted') {
            expect(find.text('Test Deleted'), person == registrar ? findsNothing : findsOneWidget);
            if (person == boss) {
              await tap(t, find.text('Test Deleted'));
              expect(find.text('Delete forever'), findsOneWidget);
              await back(t);
            }
          }
          if (x == 'Team') expect(find.text('Add person'), person == boss ? findsOneWidget : findsNothing);
          if (x == 'Security and audit log') {
            await tap(t, find.text('Audit log'));
            expect(find.textContaining('Added a patient'), findsWidgets);
            note(t, 'settings audit log');
            await tap(t, find.byTooltip('Back'));
          }
          if (phone) await back(t);
        }

        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 30));
      });
    }
  }
}
