// The AI settings on a phone and a tablet, tapped through like a user would.
// To look at them: flutter test test/ai/screens_test.dart --dart-define=SHOTS=/some/folder

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cardioreg/ai/ai_controller.dart';
import 'package:cardioreg/ai/model/saved_ai.dart';
import 'package:cardioreg/ai/ui/ai_settings_screen.dart';
import 'package:cardioreg/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const _shots = String.fromEnvironment('SHOTS');
const _key = 'good-key-1234';
const _phone = Size(390, 844), _small = Size(360, 640), _tablet = Size(1280, 800);

class _Setup {
  final google = FakeGemini();
  final secrets = MemorySecrets();
  final folder = Directory.systemTemp.createTempSync('ai_ui');
  final log = <String>[];
  final opened = <Uri>[];
  String clipboard = '';
  late final AiController ai = controllerWith(google, secrets, folder);
}

void main() {
  setUpAll(() async {
    // The real font, so that lines break like on a device. The test font is much wider.
    final fonts = '${File(Platform.resolvedExecutable).parent.parent.parent.parent.path}/artifacts/material_fonts';
    if (!Directory(fonts).existsSync()) return;
    Future<ByteData> read(String f) async => ByteData.sublistView(await File('$fonts/$f').readAsBytes());
    final roboto = FontLoader('Roboto');
    for (final w in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(read('Roboto-$w.ttf'));
    }
    await roboto.load();
    await (FontLoader('MaterialIcons')..addFont(read('MaterialIcons-Regular.otf'))).load();
  });

  /// Network and files are real futures, so they need real time.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  Future<_Setup> open(WidgetTester t, Size size, {bool canChange = true, bool withGemini = false, double text = 1}) async {
    final s = _Setup();
    t.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    addTearDown(() => s.folder.deleteSync(recursive: true));
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': s.clipboard};
      if (call.method == 'Clipboard.setData') s.clipboard = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await t.runAsync(() async {
      if (!withGemini) return;
      final r = await s.ai.test(s.ai.draft(s.ai.catalog.builtInById('gemini')!), _key);
      await s.ai.add(r.ai, _key, AiStatus.working);
    });
    await t.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: RepaintBoundary(key: const ValueKey('shot'), child: child)),
      home: AiSettingsScreen(
          ai: s.ai,
          canChange: canChange,
          onAudit: (a, n) async => s.log.add('$a: $n'),
          openUrl: (u) async {
            s.opened.add(u);
            return true;
          },
        ),
    ));
    await settle(t);
    return s;
  }

  Future<void> shot(WidgetTester t, String name) async {
    if (_shots.isEmpty) return;
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await t.pump(const Duration(milliseconds: 400));
    final box = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    await t.runAsync(() async {
      final image = await box.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  /// Saving really writes files, which takes longer on a busy build machine than one settle.
  Future<void> waitFor(WidgetTester t, Finder f) async {
    for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
      await settle(t);
    }
    expect(f, findsOneWidget);
  }

  Future<void> tap(WidgetTester t, String text) async {
    var f = find.text(text);
    for (var i = 0; i < 5 && f.evaluate().isEmpty; i++) {
      await settle(t);
    }
    if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).last);
    f = f.last;
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  Finder field(String hint) => find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == hint);

  for (final (name, size) in const [('phone', _phone), ('small phone', _small), ('tablet', _tablet)]) {
    testWidgets('$name: add Gemini, choose models, remove it', (t) async {
      final s = await open(t, size);
      expect(find.text('No AI added yet'), findsOneWidget);
      await shot(t, '$name 1 empty');
      await tap(t, 'Add an AI');
      await shot(t, '$name 2 add');
      await tap(t, 'Gemini');
      await tap(t, 'Open');
      expect(s.opened.single.host, 'aistudio.google.com');

      // Nothing to test yet.
      expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Test and save')).onPressed, isNull);
      s.clipboard = ' $_key\n';
      await tap(t, 'Paste');
      expect(t.widget<TextField>(field('Paste your key')).obscureText, isTrue);
      await shot(t, '$name 3 key');
      await tap(t, 'Test and save');
      expect(find.text('Gemini is ready'), findsOneWidget);
      expect(find.text('12 of 12 values right'), findsOneWidget);
      await shot(t, '$name 4 ready');
      await tap(t, 'Done');

      expect(s.ai.ais.single.name, 'Gemini');
      expect(s.log, ['AI added: Gemini']);
      expect(s.clipboard, '', reason: 'the key does not stay on the clipboard');
      expect(find.text('Gemini 4 Hydrogen'), findsOneWidget);
      expect(find.text('Gemini 3.8 Flash'), findsOneWidget);
      await shot(t, '$name 5 home');

      await tap(t, 'Gemini');
      expect(find.text('Ends in 1234'), findsOneWidget);
      await shot(t, '$name 6 one');

      // Free shows only free models; Paid only paid ones, and Automatic follows.
      await tap(t, 'For handwritten pages');
      expect(find.text('Gemini 4 Neon'), findsNothing);
      await shot(t, '$name 7 models');
      s.google.models.insert(0, 'gemini-helium');
      await t.tap(find.byTooltip('Get the latest models'));
      await settle(t);
      await waitFor(t, find.textContaining('1 new model: Gemini Helium.'));
      await shot(t, '$name 8 refreshed');
      await tap(t, 'Paid');
      await waitFor(t, find.textContaining('Now Gemini 4 Neon'));
      await t.scrollUntilVisible(find.byKey(const ValueKey('gemini-4-neon')), 80, scrollable: find.byType(Scrollable).last);
      expect(find.byKey(const ValueKey('gemini-helium')), findsNothing);
      expect(find.byKey(const ValueKey('gemini-3.5-flash')), findsNothing, reason: 'being switched off, and nobody says it is free or paid');
      expect(find.textContaining('Now Gemini 4 Neon'), findsOneWidget);
      await shot(t, '$name 9 paid');
      await tap(t, 'Both');
      await tap(t, 'Gemini 4 Neon');
      await waitFor(t, find.text('Chosen'));

      await tap(t, 'Remove Gemini');
      expect(find.text('Remove Gemini?'), findsOneWidget);
      await tap(t, 'Keep it');
      expect(s.ai.ais, hasLength(1));
      await tap(t, 'Remove Gemini');
      await tap(t, 'Remove Gemini');
      await waitFor(t, find.text('No AI added yet'));
      expect(s.secrets.values, isEmpty);
      expect(s.log.last, 'AI removed: Gemini');
    });
  }

  testWidgets('a wrong key goes back to the field, with the key still there', (t) async {
    final s = await open(t, _phone);
    await tap(t, 'Add an AI');
    await tap(t, 'Gemini');
    await t.enterText(field('Paste your key'), 'wrong-key');
    await tap(t, 'Test and save');
    expect(find.textContaining('didn’t accept this key'), findsOneWidget);
    expect(t.widget<TextField>(field('Paste your key')).controller!.text, 'wrong-key');
    await shot(t, 'x wrong key');
    await t.enterText(field('Paste your key'), _key);
    await t.pump();
    expect(find.textContaining('didn’t accept this key'), findsNothing);
    await tap(t, 'Test and save');
    expect(find.text('Gemini is ready'), findsOneWidget);
    // Leaving now saves nothing.
    await t.binding.handlePopRoute();
    await settle(t);
    await t.binding.handlePopRoute();
    await settle(t);
    expect(s.secrets.values, isEmpty);
    await tap(t, 'Gemini');
    expect(t.widget<TextField>(field('Paste your key')).controller!.text, isEmpty);
  });

  testWidgets('no internet: saved to be tested later, then tested', (t) async {
    final s = await open(t, _phone);
    s.google.offline = true;
    await tap(t, 'Add an AI');
    await tap(t, 'Gemini');
    await t.enterText(field('Paste your key'), _key);
    await tap(t, 'Test and save');
    expect(find.text('Couldn’t connect'), findsOneWidget);
    await shot(t, 'x offline');
    await tap(t, 'Save and test later');
    expect(s.ai.ais.single.status, AiStatus.untested);
    s.google.offline = false;
    await tap(t, 'Test the key');
    await tap(t, 'Done');
    expect(s.ai.ais.single.status, AiStatus.working);
  });

  testWidgets('the limit is used up: saved, and the page says what happens', (t) async {
    final s = await open(t, _phone);
    s.google.broken['gemini-4-hydrogen'] = (429, 'Quota exceeded, limit: 20');
    await tap(t, 'Add an AI');
    await tap(t, 'Gemini');
    await t.enterText(field('Paste your key'), _key);
    await tap(t, 'Test and save');
    expect(s.ai.ais.single.status, AiStatus.limit);
    expect(find.text('Today’s free limit is used up'), findsOneWidget);
    await shot(t, 'x limit');
  });

  testWidgets('a model that reads badly: another one is chosen and tested', (t) async {
    final s = await open(t, _phone);
    s.google.broken['gemini-4-hydrogen'] = (200, jsonEncode({'candidates': [{'content': {'parts': [{'text': '{"age": 54}'}]}}]}));
    await tap(t, 'Add an AI');
    await tap(t, 'Gemini');
    await t.enterText(field('Paste your key'), _key);
    await tap(t, 'Test and save');
    expect(find.text('This model can’t read pages'), findsOneWidget);
    await shot(t, 'x cannot read');
    await tap(t, 'Choose another model');
    await tap(t, 'Gemini 3.8 Flash');
    expect(find.text('Gemini is ready'), findsOneWidget);
  });

  testWidgets('an AI that is not in the list, by name and by address', (t) async {
    await open(t, _phone);
    await tap(t, 'Add an AI');
    await t.enterText(field('Search by name'), 'deepseek');
    await settle(t);
    expect(find.text('Found in the AI directory'), findsOneWidget);
    await shot(t, 'x search');
    await t.enterText(field('Search by name'), 'zebra');
    await settle(t);
    expect(find.textContaining('No AI called'), findsOneWidget);
    await tap(t, 'Add your own AI');
    await t.enterText(field('For example, Hospital AI'), 'Hospital AI');
    await t.enterText(field('https://'), 'http://ai.example.org/v1');
    await t.enterText(field('Paste your key'), _key);
    await tap(t, 'Test and save');
    expect(find.textContaining('isn’t secure'), findsOneWidget);
    await shot(t, 'x own');
  });

  testWidgets('someone who can’t manage the team only looks', (t) async {
    await open(t, _phone, canChange: false, withGemini: true);
    expect(find.text('Gemini'), findsOneWidget);
    expect(find.textContaining('Only a consultant'), findsOneWidget);
    expect(find.text('Add another AI'), findsNothing);
    await t.tap(find.text('Gemini'));
    await settle(t);
    expect(find.text('Ends in 1234'), findsNothing);
  });

  testWidgets('who reads printed pages', (t) async {
    final s = await open(t, _phone, withGemini: true);
    await tap(t, 'Printed pages');
    await shot(t, 'x readers');
    await tap(t, 'Gemini');
    expect(s.ai.readers.values, ['gemini']);
    expect(find.text('Chosen'), findsOneWidget);
  });

  testWidgets('large text on a small phone does not overflow', (t) async {
    await open(t, _small, withGemini: true, text: 1.8);
    await shot(t, 'x large home');
    await tap(t, 'Gemini');
    await shot(t, 'x large one');
    await tap(t, 'For handwritten pages');
    await shot(t, 'x large models');
  });
}
