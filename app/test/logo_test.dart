import 'package:cardioreg/screens/lock.dart';
import 'package:cardioreg/widgets/common.dart';
import 'package:cardioreg/widgets/launch.dart';
import 'package:cardioreg/widgets/logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _launch({bool reduceMotion = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: const LaunchGate(child: Text('app')),
      ),
    );

void main() {
  testWidgets('the navigation rail shows the CardioReg mark with a spoken name', (t) async {
    final semantics = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: NavRail(index: 0, onSelect: (_) {}))));
    expect(find.byType(CardioRegMark), findsOneWidget);
    expect(find.bySemanticsLabel('CardioReg'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the opening animation plays once, then the app is built', (t) async {
    await t.pumpWidget(_launch());
    expect(find.text('app'), findsNothing);
    await t.pump(const Duration(milliseconds: 1200));
    expect(find.text('app'), findsNothing);
    await t.pump(const Duration(milliseconds: 200));
    await t.pumpAndSettle();
    expect(find.text('app'), findsOneWidget);
    expect(find.byKey(const ValueKey('launch')), findsNothing);
  });

  testWidgets('with animations turned off the app opens at once', (t) async {
    await t.pumpWidget(_launch(reduceMotion: true));
    expect(find.text('app'), findsOneWidget);
  });

  testWidgets('the PIN pad shows the fingerprint key only when it is turned on', (t) async {
    final keys = <String>[];
    var finger = 0;
    Widget pad(VoidCallback? f) => MaterialApp(home: Scaffold(body: PinPad(onKey: keys.add, onFingerprint: f)));
    await t.pumpWidget(pad(null));
    expect(find.byIcon(Icons.fingerprint), findsNothing);
    await t.pumpWidget(pad(() => finger++));
    await t.tap(find.byIcon(Icons.fingerprint));
    await t.tap(find.text('0'));
    await t.tap(find.byIcon(Icons.backspace_outlined));
    expect(finger, 1);
    expect(keys, ['0', 'del']);
  });

  testWidgets('the PIN pad: no delete key before the first digit, no keys during a pause', (t) async {
    final keys = <String>[];
    Widget pad({bool canDelete = true, bool enabled = true}) => MaterialApp(
        home: Scaffold(body: PinPad(onKey: keys.add, onFingerprint: () {}, canDelete: canDelete, enabled: enabled)));
    await t.pumpWidget(pad(canDelete: false));
    expect(find.byIcon(Icons.backspace_outlined), findsNothing);
    await t.pumpWidget(pad(enabled: false));
    expect(find.byIcon(Icons.fingerprint), findsNothing);
    await t.tap(find.text('5'));
    expect(keys, isEmpty);
  });
}
