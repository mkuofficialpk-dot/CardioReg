// The Unlock page: six dots, a pause after five wrong PINs that survives closing the app, and the way back in.
// To save pictures: flutter test test/features/unlock_test.dart --dart-define=SHOTS=/some/folder

import 'dart:io';

import 'package:cardioreg/app/session.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/features/unlock/unlock_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screen_test_kit.dart';

class _Team extends Fake implements TeamRepository {
  _Team(this._people);
  final List<Person> _people;
  bool broken = false;
  @override
  Future<List<Person>> people() async => broken ? throw StateError('disk') : _people;
  @override
  Future<bool> checkPin(Person p, String pin) async => broken ? throw StateError('disk') : pin == '246810';
  @override
  Future<Person> add(String name, String role, String pin, Person? by) async {
    if (broken) throw StateError('disk');
    final p = Person('first', name, role);
    _people.add(p);
    return p;
  }
}

class _Services extends TestServices {
  _Services(this.team) : super(TestPatients());
  @override
  final TeamRepository team;
}

Widget _page({Future<bool> Function()? restore}) => UnlockScreen(restore: (_) => restore?.call() ?? Future.value(false));

void main() {
  setUpAll(() async {
    await loadFonts();
    final f = FontLoader('Archivo');
    for (final w in ['Medium', 'SemiBold']) {
      f.addFont(File('assets/fonts/Archivo-$w.ttf').readAsBytes().then(ByteData.sublistView));
    }
    await f.load();
  });
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(() => Session.i.lock());

  final people = [
    Person('p1', 'Dr. Surgeon One', Roles.consultant),
    Person('p2', 'Dr. Registrar Two', Roles.registrar),
    Person('p3', 'Data Three', Roles.entry),
  ];
  Future<void> type(WidgetTester t, String pin) async {
    for (final d in pin.split('')) {
      await t.ensureVisible(find.text(d));
      await t.tap(find.text(d));
      await t.pump();
    }
    await t.pump(const Duration(milliseconds: 200));
  }

  for (final (name, size, text) in devices) {
    testWidgets('$name: wrong PINs, the pause, and the right PIN', (t) async {
      final services = _Services(_Team(people));
      await openScreen(t, services, _page(), size: size, text: text);
      expect(find.text('Enter PIN'), findsOneWidget);
      expect(find.byIcon(Icons.fingerprint), findsNothing, reason: 'nobody turned it on');
      await type(t, '9');
      await t.tap(find.byIcon(Icons.backspace_outlined));
      await t.pump();
      expect(find.bySemanticsLabel('0 of 6 digits entered'), findsOneWidget);
      await type(t, '123');
      await shot(t, 'unlock-$name');
      await type(t, '456');
      expect(find.text('Wrong PIN. 4 tries left before a pause.'), findsOneWidget);
      await shot(t, 'unlock-wrong-$name');
      for (var i = 0; i < 4; i++) {
        await type(t, '111111');
      }
      expect(find.text('0:30'), findsOneWidget);
      expect(find.textContaining('5 wrong PINs'), findsOneWidget);
      await shot(t, 'unlock-paused-$name');
      await type(t, '246810');
      expect(Session.i.person, isNull, reason: 'the right PIN does nothing during the pause');

      // Closing the app does not end the pause.
      await t.pumpWidget(const SizedBox());
      await openScreen(t, services, _page(), size: size, text: text);
      expect(find.textContaining('5 wrong PINs'), findsOneWidget);

      // A pause that is over: the right PIN opens the app.
      await t.pumpWidget(const SizedBox());
      FlutterSecureStorage.setMockInitialValues(
          {'pin_fails': '5', 'pin_wait': DateTime.now().subtract(const Duration(seconds: 1)).toIso8601String()});
      await openScreen(t, services, _page(), size: size, text: text);
      expect(find.textContaining('5 wrong PINs'), findsNothing);
      await type(t, '246810');
      expect(Session.i.person?.name, 'Dr. Surgeon One');
      Session.i.lock();
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('six people: the row slides, and the last one can be chosen', (t) async {
    final many = [for (var i = 1; i <= 6; i++) Person('p$i', 'Test Person$i', Roles.entry)];
    await openScreen(t, _Services(_Team(many)), _page(), size: devices.first.$2);
    await shot(t, 'unlock-six-phone');
    await t.ensureVisible(find.text('Test Person6'));
    await t.tap(find.text('Test Person6'));
    await t.pumpAndSettle();
    await type(t, '246810');
    expect(Session.i.person?.name, 'Test Person6');
  });

  testWidgets('the last person comes first, and a database problem never locks anyone out for good', (t) async {
    FlutterSecureStorage.setMockInitialValues({'last_person': 'p3'});
    final team = _Team(people)..broken = true;
    await openScreen(t, _Services(team), _page(), size: devices.first.$2);
    team.broken = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(t.getCenter(find.text('Data Three')).dx, lessThan(t.getCenter(find.text('Dr. Surgeon One')).dx));
    team.broken = true;
    await type(t, '246810');
    expect(find.text('The PIN could not be checked. Try again.'), findsOneWidget);
    team.broken = false;
    await type(t, '246810');
    expect(Session.i.person?.name, 'Data Three');
  });

  for (final (name, size, text) in devices) {
    testWidgets('$name: a new device', (t) async {
      final team = _Team([]);
      var restores = 0;
      await openScreen(t, _Services(team), _page(restore: () async => ++restores < 0), size: size, text: text);
      Future<void> tap(String s) async {
        await t.ensureVisible(find.text(s));
        await t.tap(find.text(s));
        await t.pumpAndSettle();
      }

      await tap('I have a backup, restore it');
      expect(restores, 1);
      expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull, reason: 'a name first');
      await t.enterText(find.byType(TextField), 'Dr. Surgeon One');
      await t.pump();
      await shot(t, 'set-up-$name');
      await tap('Next: choose a PIN');
      await type(t, '12');
      await shot(t, 'choose-pin-$name');
      await type(t, '3456');
      expect(find.text('Enter the same PIN again'), findsOneWidget);
      await type(t, '123457');
      expect(find.text('The PINs are not the same. Choose again.'), findsOneWidget);
      expect(find.text('Choose a 6-digit PIN'), findsOneWidget);
      // Back: from the second PIN to the first, then to the name, which is still there.
      await type(t, '123456');
      await t.tap(find.byTooltip('Back'));
      await t.pump();
      expect(find.text('Choose a 6-digit PIN'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      expect(find.text('Dr. Surgeon One'), findsOneWidget);
      await tap('Next: choose a PIN');
      await type(t, '123456');
      await type(t, '123456');
      await t.pumpAndSettle();
      final p = (await team.people()).single;
      expect((p.name, p.role), ('Dr. Surgeon One', Roles.consultant));
      expect(find.text('Enter PIN'), findsOneWidget);
    });
  }
}
