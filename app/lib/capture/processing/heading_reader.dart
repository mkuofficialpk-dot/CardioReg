// Reads the printed words of pages with Google's on-device text recognition (free, offline): for Suggest sections, to
// tell print from handwriting, and to find what has to be covered.
// The recogniser needs a file, so each page is written to the app's private cache and deleted straight after.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';

import '../model/page_text.dart';

class HeadingReader {
  final _recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  var _n = 0;

  Future<String> read(Uint8List jpeg) async => (await _process(jpeg)).text;

  /// Every word with its place on the page.
  Future<PageText> words(Uint8List jpeg) async {
    final (width, height) = await _size(jpeg);
    final found = await _process(jpeg);
    return PageText([
      for (final block in found.blocks)
        for (final line in block.lines)
          for (final e in line.elements)
            PageWord(
              e.text,
              left: e.boundingBox.left * 1000 / width,
              top: e.boundingBox.top * 1000 / height,
              right: e.boundingBox.right * 1000 / width,
              bottom: e.boundingBox.bottom * 1000 / height,
            ),
    ]);
  }

  static Future<(int, int)> _size(Uint8List jpeg) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(jpeg);
    final about = await ui.ImageDescriptor.encoded(buffer);
    final size = (about.width, about.height);
    about.dispose();
    buffer.dispose();
    return size;
  }

  Future<RecognizedText> _process(Uint8List jpeg) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}capture_words_${DateTime.now().microsecondsSinceEpoch}_${_n++}.jpg');
    try {
      await f.writeAsBytes(jpeg, flush: true);
      return await _recognizer.processImage(InputImage.fromFilePath(f.path));
    } finally {
      try {
        if (await f.exists()) await f.delete();
      } catch (e) {
        debugPrint('Could not delete a temporary page: $e');
      }
    }
  }

  Future<void> close() => _recognizer.close();
}
