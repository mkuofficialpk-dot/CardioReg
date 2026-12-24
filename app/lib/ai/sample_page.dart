// The made-up report every AI has to read before it is used. A name on a list doesn't prove that a model can read a
// photo; this does. No patient's page is ever used for a test.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

class SamplePage {
  const SamplePage._();
  static const asset = 'assets/ai/sample_page.jpg';

  static Future<Uint8List> load() async => (await rootBundle.load(asset)).buffer.asUint8List();

  /// What is written on the page.
  static const values = <String, String>{
    'age': '54',
    'weight_kg': '68',
    'heart_rate': '78',
    'bp': '128/76',
    'hb': '12.4',
    'wbc': '8.1',
    'platelets': '236',
    'creatinine': '0.9',
    'sodium': '139',
    'potassium': '4.2',
    'hba1c': '6.7',
    'lvef': '45',
  };

  /// Fewer right than this and the model is not good enough to read pages.
  static const enough = 10;

  static final question = 'This is a photo of a made-up medical report. Read the values on it and answer with one JSON object and '
      'nothing else. Use exactly these keys: ${values.keys.join(', ')}. Give each value as it is written, without its unit. '
      'Use null for a value you cannot read.';

  /// How many values the answer has right.
  static int score(String answer) {
    final start = answer.indexOf('{'), end = answer.lastIndexOf('}');
    if (start < 0 || end <= start) return 0;
    try {
      final j = jsonDecode(answer.substring(start, end + 1));
      return j is Map ? values.entries.where((e) => _same(j[e.key], e.value)).length : 0;
    } on FormatException {
      return 0;
    }
  }

  static bool _same(Object? read, String right) {
    final text = '${read ?? ''}'.replaceAll(RegExp(r'\s'), '');
    final a = double.tryParse(text), b = double.tryParse(right);
    return a != null && b != null ? a == b : text == right;
  }
}
