import 'dart:typed_data';

import 'package:cardioreg/capture/model/capture_settings.dart';
import 'package:cardioreg/capture/model/page_cover.dart';
import 'package:cardioreg/capture/model/page_text.dart';
import 'package:cardioreg/capture/processing/text_finder.dart';
import 'package:cardioreg/capture/reading/covered_page.dart';

/// Tests whose pages are not real pictures: nothing is painted.
class NoPainter implements CoverPainter {
  const NoPainter();
  @override
  Future<Uint8List> paint(Uint8List jpeg, List<CoverBox> boxes) async => jpeg;
}

/// Finds "Name:" on every page, and as many letters as [letters] says.
class NameFinder implements TextFinder {
  const NameFinder([this.letters = _none]);
  final int Function(Uint8List jpeg) letters;
  static int _none(Uint8List _) => 0;

  @override
  Future<PageText?> words(Uint8List jpeg) async => PageText([
        const PageWord('Name:', left: 50, top: 50, right: 120, bottom: 70),
        PageWord('a' * letters(jpeg), left: 50, top: 500, right: 900, bottom: 520),
      ]);
}

/// The tablet decides by itself when it found the name.
const alone = CaptureSettings(checkCovers: false);
