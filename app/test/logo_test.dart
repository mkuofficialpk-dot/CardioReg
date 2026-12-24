import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/widgets/floating_dock.dart';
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
  testWidgets('the tablet’s tabs show the CardioReg mark with a spoken name', (t) async {
    final semantics = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SideDock(index: 0, onSelect: (_) {}, person: const Person('p', 'Dr. Test One', Roles.consultant), onLock: () {}))));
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
}
