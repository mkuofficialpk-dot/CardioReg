// The tablet's page checks against the reader lab's numbers on the same synthetic pages.
// Fixtures were made by the lab (tests/fixtures/make: OpenCV); lab_measures.json holds what the lab measured.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/processing/looks.dart';
import 'package:cardioreg/capture/processing/measure.dart';
import 'package:cardioreg/capture/processing/page_processor.dart';
import 'package:cardioreg/capture/processing/pixels.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

const _dir = 'test/capture/fixtures';

Pixels _load(String name) {
  final decoded = img.decodePng(File('$_dir/$name.png').readAsBytesSync())!.convert(numChannels: 4);
  return Pixels(decoded.width, decoded.height, 4, decoded.getBytes(order: img.ChannelOrder.rgba));
}

String _level(PageMeasure m) => m.report.retakeSuggested ? 'reject' : (m.report.issues.isEmpty ? 'good' : 'warn');

void main() {
  final lab = (jsonDecode(File('$_dir/lab_measures.json').readAsStringSync()) as Map).cast<String, dynamic>();

  group('same numbers as the lab', () {
    for (final name in lab.keys) {
      test(name, () {
        final want = (lab[name] as Map).cast<String, dynamic>();
        final page = _load(name);
        final m = Measure.page(page, originalLongSide: page.longSide);
        final q = m.report;
        final sharp = (want['sharpness'] as num).toDouble();
        expect(q.sharpness, closeTo(sharp, sharp * 0.01 + 0.2), reason: 'sharpness');
        expect(q.brightness, closeTo((want['brightness'] as num).toDouble(), 0.15), reason: 'brightness');
        expect(q.contrast, closeTo((want['contrast'] as num).toDouble(), 0.15), reason: 'contrast');
        expect(q.glare, closeTo((want['glare'] as num).toDouble(), 0.002), reason: 'glare');
        expect(_level(m), want['level'], reason: 'level');
      });
    }
  });

  test('straightens a page tilted by 4 degrees, like the lab', () {
    final angle = Looks.deskewAngle(Px.grey(_load('tilted')));
    expect(angle, closeTo((lab['tilted']['deskew'] as num).toDouble(), 0.5));
    expect(Looks.deskewAngle(Px.grey(_load('sharp'))), 0);
  });

  test('evens out a shadow only when the paper is uneven, like the lab', () {
    final (flat, unevenness) = Looks.flatten(_load('shadow'));
    expect(unevenness, closeTo((lab['shadow']['unevenness'] as num).toDouble(), 0.03));
    final (_, even) = Looks.flatten(_load('sharp'));
    expect(even, lessThanOrEqualTo(0.08));
    // After flattening, the dark left side is close to the bright right side.
    final g = Px.grey(flat);
    double column(int x) {
      var s = 0;
      for (var y = 100; y < 700; y++) {
        s += g.data[y * g.width + x];
      }
      return s / 600;
    }

    expect((column(1050) - column(50)).abs(), lessThan(30));
  });

  test('every look keeps the page and limits its size', () {
    final page = _load('sharp');
    for (final l in Look.values) {
      final out = Looks.render(page, l);
      expect(out.longSide, lessThanOrEqualTo(Looks.maxSide));
      expect(out.width / out.height, closeTo(page.width / page.height, 0.01));
    }
  });

  test('the look is saved as a JPEG that opens again', () {
    final jpeg = PageProcessor.encodeJpeg(Looks.render(_load('sharp'), Look.enhanced));
    final back = img.decodeJpg(jpeg)!;
    expect([back.width, back.height], [1100, 800]);
  });

  test('a repeat is caught; different pages are not', () {
    final a = Measure.page(_load('sharp'), originalLongSide: 1100).hash;
    final again = Measure.page(_load('blurry'), originalLongSide: 1100).hash;
    final other = Measure.page(_load('shadow'), originalLongSide: 1100).hash;
    expect(Measure.isRepeat(a, a), isTrue);
    expect(Measure.isRepeat(a, again), isTrue, reason: 'same page, photographed less sharp');
    expect(Measure.isRepeat(a, other), isFalse, reason: 'shadowed page differs strongly');
  });

  test('Rotate turns the page a quarter clockwise', () {
    // 2 x 1 grey: [a b] turned clockwise is 1 x 2: [a] over [b].
    final p = Pixels(2, 1, 1, Uint8List.fromList([10, 20]));
    final q = Px.turn(p, 1);
    expect([q.width, q.height, ...q.data], [1, 2, 10, 20]);
    expect(Px.turn(p, 2).data, [20, 10]);
    final back = Px.turn(Px.turn(p, 1), 3);
    expect([back.width, back.height, ...back.data], [2, 1, 10, 20]);
  });

  test('pixel helpers', () {
    expect(Px.fit(4000, 3000, 1500), (1500, 1125));
    expect(Px.fit(800, 600, 1500), (800, 600));
    expect(Px.u8(-3), 0);
    expect(Px.u8(300), 255);
    expect(Px.hamming('f0', '0f'), 8);
    expect(Px.hamming('f0', 'f'), -1);
    final g = Pixels(3, 1, 1, Uint8List.fromList([0, 100, 200]));
    expect(Px.percentile(g, 50), 100);
    expect(Px.percentile(g, 75), 150);
  });

  test('speed: a 12-megapixel photo is checked in the background quickly', () {
    final big = Pixels.blank(4000, 3000, 4)..data.fillRange(0, 4000 * 3000 * 4, 200);
    final (w, h) = Px.fit(big.width, big.height, PageProcessor.decodeSide);
    final decoded = Px.shrink(big, w, h);
    final watch = Stopwatch()..start();
    Measure.page(decoded, originalLongSide: 4000);
    final measured = watch.elapsedMilliseconds;
    Looks.render(decoded, Look.enhanced);
    // ignore: avoid_print
    print('check $measured ms, enhanced look ${watch.elapsedMilliseconds - measured} ms (test VM, slower than the app)');
    expect(measured, lessThan(8000));
  });
}

