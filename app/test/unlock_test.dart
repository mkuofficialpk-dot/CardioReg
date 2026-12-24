// The Unlock page: six dots, a pause after five wrong PINs that survives closing the app, and the way back in.
// To save pictures: flutter test test/unlock_test.dart --dart-define=SHOTS=/some/folder

import 'dart:io';

import 'package:cardioreg/app/session.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/screens/lock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'features/screen_test_kit.dart';

class _Team extends Fake implements TeamRepository {
  _Team(this._people);
  final List<Person> _people;
  @override
  Future<List<Person>> people() async => _people;
  @override
  Future<bool> checkPin(Person p, String pin) async => pin == '246810';
}

class _Services extends TestServices {
  _Services(this.team) : super(TestPatients());
  @override
  final TeamRepository team;
}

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
      await openScreen(t, services, const LockScreen(), size: size, text: text);
      expect(find.text('Who is signing in?'), findsOneWidget);
      expect(find.byIcon(Icons.backspace_outlined), findsNothing);
      await type(t, '123');
      expect(find.byIcon(Icons.backspace_outlined), findsOneWidget);
      await shot(t, 'unlock-$name');
      await type(t, '456');
      expect(find.text('Wrong PIN · 4 tries left before a pause'), findsOneWidget);
      await shot(t, 'unlock-wrong-$name');
      for (var i = 0; i < 4; i++) {
        await type(t, '111111');
      }
      expect(find.text('0:30'), findsOneWidget);
      expect(find.textContaining('Too many wrong PINs'), findsOneWidget);
      await shot(t, 'unlock-paused-$name');
      await type(t, '246810');
      expect(Session.i.person, isNull, reason: 'the right PIN does nothing during the pause');

      // Closing the app does not end the pause.
      await t.pumpWidget(const SizedBox());
      await openScreen(t, services, const LockScreen(), size: size, text: text);
      expect(find.textContaining('Too many wrong PINs'), findsOneWidget);

      // A pause that is over: the right PIN opens the app.
      await t.pumpWidget(const SizedBox());
      FlutterSecureStorage.setMockInitialValues(
          {'pin_fails': '5', 'pin_wait': DateTime.now().subtract(const Duration(seconds: 1)).toIso8601String()});
      await openScreen(t, services, const LockScreen(), size: size, text: text);
      expect(find.textContaining('Too many wrong PINs'), findsNothing);
      await type(t, '246810');
      expect(Session.i.person?.name, 'Dr. Surgeon One');
      Session.i.lock();
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('six people: the row slides, and the last one can be chosen', (t) async {
    final many = [for (var i = 1; i <= 6; i++) Person('p$i', 'Test Person$i', Roles.entry)];
    await openScreen(t, _Services(_Team(many)), const LockScreen(), size: devices.first.$2);
    await shot(t, 'unlock-six-phone');
    await t.ensureVisible(find.text('Test Person6'));
    await t.tap(find.text('Test Person6'));
    await t.pumpAndSettle();
    expect(find.text('Enter PIN for Test Person6'), findsOneWidget);
  });
}
