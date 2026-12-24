// Finds the words on a page with Google's on-device text recognition (free, offline). It reads print well and
// handwriting badly, so the number of letters tells the two apart (RoutePolicy holds the limits), and the places of
// the words show what has to be covered (IdentityFinder).

import 'package:flutter/foundation.dart';

import '../model/page_text.dart';
import 'heading_reader.dart';

abstract interface class TextFinder {
  /// Null when the page could not be looked at. Never throws.
  Future<PageText?> words(Uint8List jpeg);
}

class OcrTextFinder implements TextFinder {
  OcrTextFinder();
  HeadingReader? _reader;

  @override
  Future<PageText?> words(Uint8List jpeg) async {
    try {
      return await (_reader ??= HeadingReader()).words(jpeg);
    } catch (e) {
      debugPrint('Capture: the words of a page could not be found: ${e.runtimeType}');
      return null;
    }
  }
}
