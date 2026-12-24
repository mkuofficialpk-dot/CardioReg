// Counts the printed letters Google's on-device text recognition finds on a page (free, offline). It reads print
// well and handwriting badly, so the count tells the two apart; RoutePolicy holds the limits.

import 'package:flutter/foundation.dart';

import 'heading_reader.dart';

abstract interface class WritingMeter {
  /// Null when the page could not be measured. Never throws.
  Future<int?> letters(Uint8List jpeg);
}

class OcrWritingMeter implements WritingMeter {
  OcrWritingMeter();
  HeadingReader? _reader;

  static int count(String text) => RegExp('[A-Za-z]').allMatches(text).length;

  @override
  Future<int?> letters(Uint8List jpeg) async {
    try {
      return count(await (_reader ??= HeadingReader()).read(jpeg));
    } catch (e) {
      debugPrint('Capture: writing could not be measured: $e');
      return null;
    }
  }
}
