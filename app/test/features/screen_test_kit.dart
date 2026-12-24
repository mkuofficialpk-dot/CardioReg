// Shared by the screen tests of the features: the app's fonts and theme, three devices, and pictures on request
// (--dart-define=SHOTS=/some/folder).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:cardioreg/app/services.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _shots = String.fromEnvironment('SHOTS');

/// Name, size and text size.
const devices = [('phone', Size(390, 806), 1.0), ('small', Size(340, 640), 1.5), ('tablet', Size(1280, 800), 1.0)];

/// A small store in memory. [broken] makes every call fail.
class TestPatients extends Fake implements PatientRepository {
  TestPatients([List<CaseRecord>? records]) : records = [...?records];
  final List<CaseRecord> records;
  bool broken = false;
  int _made = 0;

  @override
  Future<List<CaseRecord>> all(Person viewer) async => broken ? throw StateError('disk') : records.where(viewer.canSee).toList();

  @override
  Future<MrnMatches> byMrn(String mrn, Person viewer) async {
    if (broken) throw StateError('disk');
    final all = records.where((r) => r.mrn.trim().toUpperCase() == mrn.trim().toUpperCase());
    final seen = all.where(viewer.canSee).toList();
    return (records: seen, hidden: seen.length < all.length);
  }

  @override
  Future<CaseRecord> create(Map<String, Object?> data, Person by, {Set<String> unverified = const {}}) async {
    if (broken) throw StateError('disk');
    final r = CaseRecord('new-${++_made}', {...data}, {...unverified}, '', '', by.name, by.name);
    records.add(r);
    return r;
  }

  @override
  Future<void> save(CaseRecord record, Person by, {Iterable<String> changed = const []}) async {
    if (broken) throw StateError('disk');
    records
      ..removeWhere((r) => r.id == record.id)
      ..add(record);
  }
}

class TestAudit extends Fake implements AuditLog {
  final lines = <String>[];
  bool broken = false;
  @override
  Future<void> add(Person by, String action, {String? caseId, String? detail}) async =>
      broken ? throw StateError('disk') : lines.add('$action $caseId $detail');
}

/// Only what the screens under test may need; using anything else fails the test.
class TestServices extends Fake implements AppServices {
  TestServices(this.patients, [AuditLog? audit]) : audit = audit ?? TestAudit();
  @override
  final PatientRepository patients;
  @override
  final AuditLog audit;
}

Future<void> loadFonts() async {
  final fonts = '${File(Platform.resolvedExecutable).parent.parent.parent.parent.path}/artifacts/material_fonts';
  if (!Directory(fonts).existsSync()) return;
  Future<ByteData> read(String f) async => ByteData.sublistView(await File('$fonts/$f').readAsBytes());
  await (FontLoader('Roboto')..addFont(read('Roboto-Regular.ttf'))..addFont(read('Roboto-Medium.ttf'))..addFont(read('Roboto-Bold.ttf'))).load();
  await (FontLoader('MaterialIcons')..addFont(read('MaterialIcons-Regular.otf'))).load();
}

/// Opens [screen] from an empty first page; what it pops with is the answer of the returned function.
Future<Object? Function()> openScreen(WidgetTester t, AppServices services, Widget screen, {required Size size, double text = 1}) async {
  t.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final nav = GlobalKey<NavigatorState>();
  Object? answer;
  await t.pumpWidget(AppScope(
    services: services,
    child: MaterialApp(
      navigatorKey: nav,
      debugShowCheckedModeBanner: false,
      theme: buildTheme().copyWith(textTheme: buildTheme().textTheme.apply(fontFamily: 'Roboto')),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: RepaintBoundary(key: const ValueKey('shot'), child: child)),
      home: const Scaffold(),
    ),
  ));
  nav.currentState!.push<Object?>(MaterialPageRoute(builder: (_) => screen)).then((v) => answer = v);
  await t.pumpAndSettle();
  return () => answer;
}

Future<void> shot(WidgetTester t, String name) async {
  await t.pumpAndSettle();
  expect(t.takeException(), isNull, reason: name);
  if (_shots.isEmpty) return;
  final box = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
  await t.runAsync(() async {
    final image = await box.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await (File('$_shots/$name.png')..parent.createSync(recursive: true)).writeAsBytes(bytes!.buffer.asUint8List());
  });
}
