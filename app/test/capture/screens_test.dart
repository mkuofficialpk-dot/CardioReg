// The reading screens open and show the right groups (made-up reader results only).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cardioreg/capture/model/capture_page.dart';
import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/model/quality.dart';
import 'package:cardioreg/capture/model/read_job.dart';
import 'package:cardioreg/capture/model/section_read.dart';
import 'package:cardioreg/capture/processing/measure.dart';
import 'package:cardioreg/capture/processing/page_processor.dart';
import 'package:cardioreg/capture/processing/pixels.dart';
import 'package:cardioreg/capture/reading/read_queue.dart';
import 'package:cardioreg/capture/reading/page_reader.dart';
import 'package:cardioreg/capture/session/capture_controller.dart';
import 'package:cardioreg/capture/sources/sources.dart';
import 'package:cardioreg/capture/store/capture_repository.dart';
import 'package:cardioreg/capture/store/page_vault.dart';
import 'package:cardioreg/capture/ui/icu_values_screen.dart';
import 'package:cardioreg/capture/ui/page_screen.dart';
import 'package:cardioreg/capture/ui/pages_screen.dart';
import 'package:cardioreg/capture/ui/section_screen.dart';
import 'package:cardioreg/capture/ui/widgets.dart';
import 'package:cardioreg/capture/ui/values_screen.dart';
import 'package:cardioreg/fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cover_fakes.dart';
import 'wait.dart';

Map<String, Object?> _fixture(String name) =>
    (jsonDecode(File('test/capture/fixtures/$name.json').readAsStringSync()) as Map).cast<String, Object?>();

class _MemKeys implements VaultKeyStore {
  List<int>? key;
  @override
  Future<List<int>?> read() async => key;
  @override
  Future<void> write(List<int> k) async => key = k;
}

class _FakeProcessor extends PageProcessor {
  const _FakeProcessor();
  @override
  Future<DecodedPage> decode(Uint8List encoded) async => DecodedPage(Pixels(1, 1, 4, Uint8List.fromList([200, encoded[0], 0, 255])), 3000);
  @override
  Future<PageMeasure> measure(DecodedPage page) async => PageMeasure(
      QualityReport.judge(sharpness: 200, brightness: 180, contrast: 50, glare: 0, longSidePx: 3000),
      page.rgba.data[1].toRadixString(16).padLeft(64, '0'));
  @override
  Future<Uint8List> look(DecodedPage page, Look look) async => Uint8List.fromList([page.rgba.data[1]]);
}

class _FixtureReader implements PageReader {
  @override
  Future<bool> get isSetUp async => true;

  @override
  Future<PageOutcome> read(PageRequest request, {bool Function()? cancelled}) async =>
      PageRead(PageAnswer(_fixture(request.section == CaptureSection.icu ? 'reading_icu' : 'reading_labs')));
}

/// A page's letter count is ten times its first byte.
final _finder = NameFinder((page) => page[0] * 10);

void main() {
  setUpAll(() => Fields.loadFromString(File('assets/fields.json').readAsStringSync()));

  late Directory dir;
  late ReadQueue queue;
  late CaptureController c;

  Future<void> prepare(WidgetTester tester) => tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('screens_test');
        final repo = MemoryCaptureRepository();
        final vault = await PageVault.open(dir, _MemKeys());
        queue = ReadQueue(repo, vault, () => _FixtureReader(), painter: const NoPainter());
        c = CaptureController(caseId: 'case-1', repository: repo, vault: vault, processor: const _FakeProcessor(), queue: queue, finder: _finder);
        await c.load();
        await c.saveSettings(alone);
        for (final s in [CaptureSection.labs, CaptureSection.icu]) {
          await c.addPages(s, Stream.fromIterable([IncomingPage(Uint8List.fromList([s.index + 1, 0]), PageSource.scanner)]));
        }
        await waitUntil(() => c.isIdle, 'page checks');
        await c.read(CaptureSection.labs);
        await c.read(CaptureSection.icu);
        await waitUntil(() => c.isIdle && queue.isIdle, 'reading');
        expect(c.stateOf(CaptureSection.labs), ReadState.read, reason: '${c.readOf(CaptureSection.labs)?.failureText}');
        expect(c.stateOf(CaptureSection.icu), ReadState.read, reason: '${c.readOf(CaptureSection.icu)?.failureText}');
      });

  void dumpTexts() {
    final texts = [
      for (final e in find.byType(Text).evaluate()) (e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText(),
    ];
    // ignore: avoid_print
    print('SCREEN TEXT: ${texts.join(' | ')}');
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => waitUntil(() => c.isIdle && queue.isIdle, 'page checks and reading'));
    c.dispose();
    queue.dispose();
    await tester.runAsync(() => dir.delete(recursive: true));
  }

  testWidgets('lab values: red first, could not read, lists, text, confirm all', (tester) async {
    await prepare(tester);
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: ValuesScreen(controller: c, section: CaptureSection.labs)));
    await tester.pump();
    dumpTexts();
    expect(find.text('Look at these first (2)'), findsOneWidget);
    expect(find.text('Could not read (1)'), findsOneWidget);
    expect(find.text('Type it'), findsOneWidget);
    expect(find.textContaining('LIMA → LAD'), findsOneWidget);
    expect(find.textContaining('Text, copied as written'), findsOneWidget);
    expect(find.text('I checked all 5 — confirm all'), findsOneWidget);
    expect(find.text('Red values need their own tap first'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('ICU: flagged hours first, then the app\'s own grid', (tester) async {
    await prepare(tester);
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: IcuValuesScreen(controller: c)));
    await tester.pump();
    dumpTexts();
    expect(find.text('Look at these first (2)'), findsOneWidget);
    expect(find.textContaining('I checked all'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('Pages list: read sections show their values to check', (tester) async {
    await prepare(tester);
    await tester.pumpWidget(MaterialApp(home: PagesScreen(controller: c, patientLabel: 'Test patient')));
    await tester.pump();
    dumpTexts();
    expect(find.textContaining('to check'), findsWidgets);
    expect(find.textContaining('Review all'), findsOneWidget);
    expect(c.allRead, isTrue);
    await finish(tester);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('Tablet: the list stays on the left, the chosen section opens beside it', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepare(tester);
    await tester.pumpWidget(MaterialApp(home: PagesScreen(controller: c, patientLabel: 'Test patient')));
    await settle(tester);
    expect(find.text('Choose a section'), findsOneWidget);
    expect(find.textContaining('Review all'), findsOneWidget);

    await tester.tap(find.text('Lab reports'));
    await settle(tester);
    if (find.text('Choose a section').evaluate().isNotEmpty) dumpTexts();
    expect(find.text('Choose a section'), findsNothing);
    expect(find.text('Lab reports'), findsAtLeastNWidgets(2), reason: 'in the list and as the title of the pane');
    expect(find.text('Discharge summary'), findsOneWidget, reason: 'the list stays');

    // Another section replaces it in one tap.
    await tester.tap(find.text('ICU flow sheet'));
    await settle(tester);
    expect(find.text('ICU flow sheet'), findsAtLeastNWidgets(2));
    expect(find.text('Lab reports'), findsOneWidget);

    // Back closes the section first and keeps the module open.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Choose a section'), findsOneWidget);
    expect(find.byType(PagesScreen), findsOneWidget);
    await finish(tester);
  });

  testWidgets('Phone: a section still opens as its own screen', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepare(tester);
    await tester.pumpWidget(MaterialApp(home: PagesScreen(controller: c, patientLabel: 'Test patient')));
    await settle(tester);
    expect(find.text('Choose a section'), findsNothing);

    await tester.tap(find.text('Lab reports'));
    await settle(tester);
    expect(find.text('Lab reports'), findsWidgets);
    expect(find.text('Discharge summary'), findsNothing, reason: 'the list is behind the section');
    await finish(tester);
  });

  testWidgets('Handwritten pages carry a pen, and one tap corrects a page', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepare(tester);
    const section = CaptureSection.discharge;
    await tester.runAsync(() async {
      await c.addPages(section, Stream.fromIterable([
        for (final n in [60, 5]) IncomingPage(Uint8List.fromList([n, 0]), PageSource.scanner),
      ]));
      c.clearJustAdded();
      await waitUntil(() => c.isIdle, 'page checks');
    });
    await tester.pumpWidget(MaterialApp(home: SectionScreen(controller: c, section: section)));
    await settle(tester);
    expect(find.byType(HandwrittenMark), findsOneWidget, reason: 'page 1 is print and has no mark');

    final printed = c.pagesIn(section).first;
    await tester.pumpWidget(MaterialApp(home: PageScreen(controller: c, section: section, initialId: printed.id)));
    await settle(tester);
    expect(find.text('Printed'), findsOneWidget);
    await tester.tap(find.text('Change to handwritten'));
    await tester.runAsync(() => waitUntil(() => queue.isIdle && c.page(printed.id)!.writingChoice != null, 'the choice'));
    await settle(tester);
    expect(find.text('Page 1 set to handwritten'), findsOneWidget);
    expect(find.text('Handwritten'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(find.text('Printed'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('An ICU sheet has no writing to correct', (tester) async {
    await prepare(tester);
    final sheet = c.pagesIn(CaptureSection.icu).single;
    await tester.pumpWidget(MaterialApp(home: PageScreen(controller: c, section: CaptureSection.icu, initialId: sheet.id)));
    await settle(tester);
    expect(find.textContaining('Change to'), findsNothing);
    await finish(tester);
  });
}
