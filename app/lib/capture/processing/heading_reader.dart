// Reads the printed words of pages with Google's on-device text recognition (free, offline), for Suggest sections.
// The recogniser needs a file, so each page is written to the app's private cache and deleted straight after.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';

class HeadingReader {
  final _recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  var _n = 0;

  Future<String> read(Uint8List jpeg) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}capture_words_${DateTime.now().microsecondsSinceEpoch}_${_n++}.jpg');
    try {
      await f.writeAsBytes(jpeg, flush: true);
      final res = await _recognizer.processImage(InputImage.fromFilePath(f.path));
      return res.text;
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
