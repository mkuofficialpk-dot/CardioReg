// Every screen of the page reader on a phone, a small phone with large letters, and a tablet: nothing may overflow or fail.
// To save the pictures, to lay beside the design:
//   flutter test test/capture/pictures_test.dart --dart-define=SHOTS=/some/folder
// Made-up pages and values only.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/ui/cover_screen.dart';
import 'package:cardioreg/capture/model/page_cover.dart';
import 'package:cardioreg/capture/model/capture_settings.dart';
import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/model/quality.dart';
import 'package:cardioreg/capture/model/section_read.dart';
import 'package:cardioreg/capture/processing/measure.dart';
import 'package:cardioreg/capture/processing/page_processor.dart';
import 'package:cardioreg/capture/processing/pixels.dart';
import 'package:cardioreg/capture/reading/page_reader.dart';
import 'package:cardioreg/capture/reading/read_queue.dart';
import 'package:cardioreg/capture/session/capture_controller.dart';
import 'package:cardioreg/capture/sources/sources.dart';
import 'package:cardioreg/capture/model/capture_page.dart';
import 'package:cardioreg/capture/model/read_job.dart';
import 'package:cardioreg/capture/store/capture_repository.dart';
import 'package:cardioreg/capture/store/page_vault.dart';
import 'package:cardioreg/capture/ui/pages_screen.dart';
import 'package:cardioreg/capture/ui/privacy_screen.dart';
import 'package:cardioreg/capture/ui/section_screen.dart';
import 'package:cardioreg/capture/ui/sheets.dart';
import 'package:cardioreg/capture/ui/sort_screen.dart';
import 'package:cardioreg/capture/ui/widgets.dart';
import 'package:cardioreg/fields.dart';
import 'package:cardioreg/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cover_fakes.dart';
import 'wait.dart';

const _shots = String.fromEnvironment('SHOTS');

class _MemKeys implements VaultKeyStore {
  List<int>? key;
  @override
  Future<List<int>?> read() async => key;
  @override
  Future<void> write(List<int> k) async => key = k;
}

/// The pictures of the made-up pages: 0 a flow sheet, 1 a lab report, 2 a written note.
late final List<Uint8List> _pages;

/// A page's first byte is its kind, the second says what the check finds, the third makes it different from the others.
class _Processor extends PageProcessor {
  const _Processor();
  @override
  Future<DecodedPage> decode(Uint8List b) async => DecodedPage(Pixels(1, 1, 4, Uint8List.fromList([b[0], b[1], b[2], 255])), 3000);
  @override
  Future<PageMeasure> measure(DecodedPage page) async {
    final d = page.rgba.data;
    return PageMeasure(
        QualityReport.judge(sharpness: d[1] == 1 ? 10 : 200, brightness: 180, contrast: 50, glare: d[1] == 2 ? .2 : 0, longSidePx: 3000),
        List.filled(32, d[2].toRadixString(16).padLeft(2, '0')).join());
  }

  @override
  Future<Uint8List> look(DecodedPage page, Look look) async => _pages[page.rgba.data[0]];
}

/// Answers from files; a section in [slow] never finishes, one in [failing] fails.
class _Reader implements PageReader {
  Set<CaptureSection> slow = {}, failing = {}, offline = {};
  final _answered = <CaptureSection>{};

  @override
  Future<bool> get isSetUp async => true;


  @override
  Future<PageOutcome> read(PageRequest request, {bool Function()? cancelled}) async {
    final s = request.section;
    if (offline.contains(s)) return const PageFailed(ReadFailure.offline, 'no internet');
    if (failing.contains(s)) return const PageFailed(ReadFailure.other, 'the reader was busy');
    while (slow.contains(s)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (!_answered.add(s)) return const PageRead(PageAnswer({'cardioreg': <String, Object?>{}}));
    final file = switch (s) { CaptureSection.icu => 'design_icu', CaptureSection.operation => 'design_operation', _ => 'design_labs' };
    return PageRead(PageAnswer((jsonDecode(File('test/capture/fixtures/$file.json').readAsStringSync()) as Map).cast<String, Object?>()));
  }
}

Future<Uint8List> _drawPage(int kind) async {
  const w = 600.0, h = 800.0;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  void bar(double x, double y, double bw, double bh, Color c) => canvas.drawRect(Rect.fromLTWH(x, y, bw, bh), Paint()..color = c);
  const dark = Color(0xFF344054), grey = Color(0xFF98A2B3), pen = Color(0xFF3F56B5);
  bar(0, 0, w, h, Colors.white);
  bar(40, 36, 210, 22, dark);
  if (kind == 0) {
    bar(360, 36, 200, 22, grey);
    final line = Paint()
      ..color = const Color(0xFF8A97AB)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    for (var r = 0; r <= 14; r++) {
      canvas.drawLine(Offset(40, 130 + r * 45), Offset(560, 130 + r * 45), line);
      if (r == 14) break;
      bar(50, 146 + r * 45, 70, 12, dark);
      for (var c = 0; c < 8; c++) {
        if ((r * 5 + c * 3) % 7 != 0) bar(142 + c * 53, 146 + r * 45, 22.0 + (r + c) % 3 * 5, 13, pen);
      }
    }
    for (var c = 0; c <= 8; c++) {
      canvas.drawLine(Offset(c == 0 ? 130 : 130 + c * 53.7, 130), Offset(c == 0 ? 130 : 130 + c * 53.7, 760), line);
    }
  } else {
    bar(40, 84, 520, 8, grey);
    for (var r = 0; r < 14; r++) {
      if (kind == 1) {
        bar(40, 130 + r * 45, 130.0 + (r * 37) % 90, 12, const Color(0xFF5B6478));
        bar(340, 130 + r * 45, 60.0 + (r * 29) % 50, 13, pen);
      } else if (r % 5 != 4) {
        bar(40, 130 + r * 45, 380.0 + (r * 67) % 140, 10, r > 5 ? pen : grey);
      }
    }
  }
  final image = await rec.endRecording().toImage(w.toInt(), h.toInt());
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void main() {
  setUpAll(() async {
    Fields.loadFromString(File('assets/fields.json').readAsStringSync());
    _pages = [for (var k = 0; k < 3; k++) await _drawPage(k)];
    final fonts = '${File(Platform.resolvedExecutable).parent.parent.parent.parent.path}/artifacts/material_fonts';
    if (!Directory(fonts).existsSync()) return;
    Future<ByteData> read(String f) async => ByteData.sublistView(await File('$fonts/$f').readAsBytes());
    await (FontLoader('Roboto')..addFont(read('Roboto-Regular.ttf'))..addFont(read('Roboto-Medium.ttf'))..addFont(read('Roboto-Bold.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(read('MaterialIcons-Regular.otf'))).load();
  });

  const devices = {
    'phone': (Size(390, 806), 1.0),
    'small': (Size(340, 640), 1.5),
    'tablet': (Size(1280, 800), 1.0),
  };

  for (final MapEntry(key: name, value: (size, text)) in devices.entries) {
    group(name, () {
      late Directory dir;
      late ReadQueue queue;
      late CaptureController c;
      late _Reader reader;
      final key = GlobalKey();
      final nav = GlobalKey<NavigatorState>();

      Future<void> settle(WidgetTester t) async {
        // Pictures are opened in real time, everything else in the test's own.
        for (var i = 0; i < 6; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
          await t.pump(const Duration(milliseconds: 120));
        }
      }

      Future<void> shot(WidgetTester t, String file) async {
        await settle(t);
        expect(t.takeException(), isNull, reason: file);
        if (_shots.isEmpty) return;
        await t.runAsync(() async {
          final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await (File('$_shots/$name/$file.png')..parent.createSync(recursive: true)).writeAsBytes(png!.buffer.asUint8List());
        });
      }

      Future<void> start(WidgetTester t) async {
        t.view
          ..physicalSize = size * 2
          ..devicePixelRatio = 2;
        addTearDown(t.view.reset);
        debugDisableShadows = _shots.isEmpty;
        await t.runAsync(() async {
          dir = await Directory.systemTemp.createTemp('reader_pictures');
          final repo = MemoryCaptureRepository();
          final vault = await PageVault.open(dir, _MemKeys());
          reader = _Reader();
          queue = ReadQueue(repo, vault, () => reader, painter: const NoPainter());
          c = CaptureController(caseId: 'case-1', repository: repo, vault: vault, processor: const _Processor(), queue: queue, finder: const NameFinder());
          await c.load();
          await c.saveSettings(alone);
        });
      }

      Future<void> show(WidgetTester t, Widget screen) async {
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(RepaintBoundary(
          key: key,
          child: MaterialApp(
            navigatorKey: nav,
            debugShowCheckedModeBanner: false,
            // The button styles of the theme name no font, so the tests would draw them in their own wide one.
            theme: buildTheme().copyWith(textTheme: buildTheme().textTheme.apply(fontFamily: 'Roboto')),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text), disableAnimations: true),
              child: child!,
            ),
            home: screen,
          ),
        ));
        await settle(t);
      }

      var n = 0;
      Future<void> add(WidgetTester t, CaptureSection s, List<int> kinds, {int found = 0, bool fresh = false}) => t.runAsync(() async {
            await c.addPages(s, Stream.fromIterable([
              for (final k in kinds) IncomingPage(Uint8List.fromList([k, k == kinds.last ? found : 0, ++n * 7 % 256]), PageSource.scanner),
            ]));
            if (!fresh) c.clearJustAdded();
            await waitUntil(() => c.isIdle, 'page checks');
          });

      Future<void> read(WidgetTester t, List<CaptureSection> sections) => t.runAsync(() async {
            for (final s in sections) {
              await c.read(s);
            }
            await waitUntil(
                () => sections.every((s) => reader.slow.contains(s) || (c.stateOf(s) != ReadState.waiting && c.stateOf(s) != ReadState.reading)),
                'reading');
          });

      Future<void> finish(WidgetTester t) async {
        debugDisableShadows = true;
        reader.slow = {};
        await t.pumpWidget(const SizedBox());
        await t.runAsync(() => waitUntil(() => c.isIdle && queue.isIdle, 'the end'));
        c.dispose();
        queue.dispose();
        await t.runAsync(() => dir.delete(recursive: true));
      }

      Widget pages() => PagesScreen(controller: c, patientLabel: 'Test patient');

      /// The section on its own on a phone, beside the list on a tablet.
      Future<void> openSection(WidgetTester t, CaptureSection s) async {
        await show(t, pages());
        await t.scrollUntilVisible(find.text(s.title).first, 120, scrollable: find.byType(Scrollable).first);
        await t.tap(find.text(s.title).first);
        await settle(t);
      }

      testWidgets('collecting pages', (t) async {
        await start(t);
        await show(t, pages());
        await shot(t, 's03-pages-empty');
        await openSection(t, CaptureSection.echoCath);
        await shot(t, 's08-section-empty');
        await t.tap(find.text('Default look'));
        await shot(t, 's09-look');
        nav.currentState!.pop();
        await add(t, CaptureSection.icu, [0, 0, 0]);
        await add(t, CaptureSection.operation, [2], found: 1);
        await add(t, CaptureSection.labs, [1, 1]);
        await add(t, CaptureSection.notSure, [2]);
        await show(t, pages());
        await shot(t, 's04-pages');
        await t.tap(find.byTooltip('More').first);
        await shot(t, 's06-menu');
        await t.tap(find.text('Delete all pages'));
        await shot(t, 's07-delete-all');
        await t.tap(find.text('Cancel'));
        await openSection(t, CaptureSection.icu);
        await shot(t, 's21-section');
        await t.longPress(find.byType(PageSheet).at(0));
        await shot(t, 's23-select');
        await t.tap(find.text('Move to…'));
        await shot(t, 's26-move-one');
        nav.currentState!.maybePop();
        await finish(t);
      });

      testWidgets('new pages and what the check finds', (t) async {
        await start(t);
        await add(t, CaptureSection.icu, [0, 0, 0], fresh: true);
        await show(t, SectionScreen(controller: c, section: CaptureSection.icu));
        await shot(t, 's17-sharp');
        await add(t, CaptureSection.labs, [1, 1, 1], found: 1, fresh: true);
        await show(t, SectionScreen(controller: c, section: CaptureSection.labs));
        await shot(t, 's18-blurry');
        c.clearJustAdded();
        await settle(t);
        await t.tap(find.text('Read 3 pages'));
        await shot(t, 's21b-blurry-question');
        nav.currentState!.pop();
        final tips = icuTips(nav.currentContext!, (_) {});
        await shot(t, 's10-icu-tips');
        nav.currentState!.pop();
        await tips;
        scannerNotReady(nav.currentContext!, 'details').ignore();
        await shot(t, 's12-scanner');
        nav.currentState!.pop();
        await finish(t);
      });

      testWidgets('checking what is covered', (t) async {
        await start(t);
        await t.runAsync(() => c.saveSettings(CaptureSettings.defaults));
        await add(t, CaptureSection.labs, [1, 1]);
        await openSection(t, CaptureSection.labs);
        await t.tap(find.text('Read 2 pages'));
        Future<void> shown() async {
          for (var i = 0; i < 6; i++) {
            await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
            await t.pump(const Duration(milliseconds: 200));
          }
        }

        List<CoverBox> boxes() => t.widget<CoverCanvas>(find.byType(CoverCanvas)).boxes;
        await shown();
        await shot(t, 's50-cover');
        final found = boxes();
        expect(found, hasLength(1), reason: 'the tablet found the name');

        // Draw over a line, take it back, draw again, and take away the first one with a tap.
        final page = t.getCenter(find.byType(CoverCanvas));
        await t.dragFrom(page, const Offset(90, 40));
        await shown();
        expect(boxes(), hasLength(2));
        await t.tap(find.byTooltip('Undo'));
        await shown();
        expect(boxes(), found);
        await t.dragFrom(page, const Offset(90, 40));
        await shown();
        await shot(t, 's51-cover-drawn');
        await t.tapAt(page + const Offset(70, 30));
        await shown();
        expect(boxes(), found);

        expect(c.stateOf(CaptureSection.labs), ReadState.notRead, reason: 'nothing is read before every page is agreed with');
        await t.tap(find.text('All covered, next page'));
        await shown();
        await t.tap(find.text('All covered, read them'));
        await shown();
        expect(find.byType(CoverScreen), findsNothing);
        // Started by the tap, so the reading moves on with the frames.
        for (var i = 0; i < 20 && c.stateOf(CaptureSection.labs) != ReadState.read; i++) {
          await shown();
        }
        expect(c.stateOf(CaptureSection.labs), ReadState.read);
        await shown();
        await finish(t);
      });

      testWidgets('a page full screen, sorting, privacy', (t) async {
        await start(t);
        await add(t, CaptureSection.icu, [0, 0]);
        await add(t, CaptureSection.notSure, [0, 1, 2, 0, 1, 1, 2, 0, 1, 2, 2, 1]);
        await openSection(t, CaptureSection.icu);
        await t.tap(find.byType(PageSheet).at(0));
        await shot(t, 's25-viewer');
        await show(t, SortScreen(controller: c));
        await shot(t, 's27-sort');
        for (final i in [0, 3]) {
          await t.tap(find.byType(PageSheet).at(i));
        }
        await shot(t, 's28-sort-selected');
        await t.tap(find.text('Move 2 to…'));
        await shot(t, 's30-move-several');
        nav.currentState!.pop();
        await settle(t);
        await t.longPress(find.byType(PageSheet).at(3));
        await shot(t, 's29-preview');
        await show(t, PrivacyScreen(controller: c));
        await shot(t, 's43-privacy');
        await finish(t);
      });

      testWidgets('reading and checking the values', (t) async {
        await start(t);
        await add(t, CaptureSection.icu, [0, 0, 0]);
        await add(t, CaptureSection.operation, [2, 2]);
        await add(t, CaptureSection.labs, [1, 1, 1]);
        await add(t, CaptureSection.discharge, [2]);
        reader
          ..slow = {CaptureSection.icu}
          ..failing = {CaptureSection.discharge};
        await read(t, [CaptureSection.operation, CaptureSection.discharge]);
        await read(t, [CaptureSection.icu]);
        await show(t, pages());
        await shot(t, 's33-reading');
        reader.slow = {};
        await read(t, [CaptureSection.icu, CaptureSection.labs]);
        await openSection(t, CaptureSection.labs);
        await shot(t, 's36-labs');
        await t.tap(find.text('Creatinine (mg/dL)').first);
        await shot(t, 's36-value');
        nav.currentState!.pop();
        await openSection(t, CaptureSection.operation);
        await shot(t, 's36b-operation');
        await openSection(t, CaptureSection.icu);
        await shot(t, 's34-icu');
        final list = t.state<ScrollableState>(find.ancestor(of: find.text('Look at these first (3)'), matching: find.byType(Scrollable)).first).position;
        list.jumpTo(list.maxScrollExtent < 560 ? list.maxScrollExtent : 560);
        await shot(t, 's34-icu-table');
        list.jumpTo(0);
        await settle(t);
        for (final (tab, file) in [('Events', 's34b-icu-events'), ('Labs', 's34c-icu-labs'), ('Fluids', 's34d-icu-fluids')]) {
          await t.tap(find.text(tab).last);
          await shot(t, file);
        }
        await t.tap(find.text('Hourly').last);
        await settle(t);
        await t.tap(find.text('Systolic BP'));
        await shot(t, 's35-hour');
        nav.currentState!.pop();
        await settle(t);
        await t.tap(find.textContaining('I checked all'));
        await shot(t, 's34-icu-confirmed');
        await finish(t);
      });
    });
  }
}
