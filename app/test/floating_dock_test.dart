import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cardioreg/widgets/common.dart';
import 'package:cardioreg/widgets/floating_dock.dart';

const _filled = [Icons.people_alt, Icons.manage_search, Icons.calculate, Icons.settings];

Widget _host({required int index, required bool mini, int badge = 0, ValueChanged<int>? onSelect, VoidCallback? onExpand}) =>
    MaterialApp(
      home: Scaffold(
        extendBody: true,
        body: const SizedBox.expand(),
        bottomNavigationBar: FloatingDock(
          items: NavRail.items,
          selectedIcons: _filled,
          index: index,
          onSelect: onSelect ?? (_) {},
          mini: mini,
          onExpand: onExpand ?? () {},
          badge: badge,
        ),
      ),
    );

ScrollMetrics _at(double pixels) => FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: 2000,
      pixels: pixels,
      viewportDimension: 700,
      axisDirection: AxisDirection.down,
      devicePixelRatio: 1,
    );

void main() {
  testWidgets('open: four tabs with labels, badge on Patients, tap switches tab', (tester) async {
    var picked = -1;
    await tester.pumpWidget(_host(index: 0, mini: false, badge: 3, onSelect: (i) => picked = i));
    for (final it in NavRail.items) {
      expect(find.text(it.$2), findsWidgets);
    }
    expect(find.text('3'), findsWidgets);
    await tester.tap(find.text('Explore'));
    expect(picked, 1);
  });

  testWidgets('no badge when nothing needs checking', (tester) async {
    await tester.pumpWidget(_host(index: 0, mini: false));
    expect(find.byType(Badge), findsNothing);
  });

  testWidgets('shrunk: only the current tab, no labels, tap opens it again', (tester) async {
    var opened = false;
    await tester.pumpWidget(_host(index: 2, mini: true, onExpand: () => opened = true));
    await tester.pumpAndSettle();
    expect(find.text('Scores'), findsNothing);
    expect(find.byIcon(Icons.calculate), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Show tabs. Now on Scores')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.calculate));
    expect(opened, isTrue);
  });

  test('scrolling: down shrinks, up opens, top and end open', () {
    expect(FloatingDock.miniAfter(_at(600), 12), isTrue, reason: 'scrolling down');
    expect(FloatingDock.miniAfter(_at(600), -12), isFalse, reason: 'a small scroll up');
    expect(FloatingDock.miniAfter(_at(600), 2), isNull, reason: 'a tiny move changes nothing');
    expect(FloatingDock.miniAfter(_at(10), 12), isFalse, reason: 'near the top');
    expect(FloatingDock.miniAfter(_at(1998), 12), isFalse, reason: 'at the end of the list');
  });

  test('sideways scrolling leaves the bar alone', () {
    final sideways = FixedScrollMetrics(
      minScrollExtent: 0,
      maxScrollExtent: 2000,
      pixels: 600,
      viewportDimension: 700,
      axisDirection: AxisDirection.right,
      devicePixelRatio: 1,
    );
    expect(FloatingDock.miniAfter(sideways, 40), isNull);
  });
}
