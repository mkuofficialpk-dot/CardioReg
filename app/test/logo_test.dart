import 'package:cardioreg/widgets/common.dart';
import 'package:cardioreg/widgets/logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the navigation rail shows the CardioReg mark with a spoken name', (t) async {
    final semantics = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: NavRail(index: 0, onSelect: (_) {}))));
    expect(find.byType(CardioRegMark), findsOneWidget);
    expect(t.getSize(find.byType(CardioRegMark)), const Size.square(32));
    expect(find.bySemanticsLabel('CardioReg'), findsOneWidget);
    semantics.dispose();
  });
}
