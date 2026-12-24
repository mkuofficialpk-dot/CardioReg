// Gets the one JSON object out of an AI's reply and repairs the small mistakes AIs make in it. Never adds content.

import 'dart:convert';

/// The reply holds no usable JSON.
class ReplyException implements Exception {
  const ReplyException();
}

Map<String, Object?> readReply(String text) {
  // Some models show their thinking first.
  final t = text.replaceAll(RegExp(r'<think>.*?(</think>|$)', dotAll: true), '');
  final start = t.indexOf('{'), end = t.lastIndexOf('}');
  if (start < 0 || end <= start) throw const ReplyException();
  final body = t.substring(start, end + 1);
  for (final attempt in [body, _repaired(body)]) {
    try {
      final j = jsonDecode(attempt);
      if (j is Map) return j.cast<String, Object?>();
    } on FormatException {
      continue;
    }
  }
  throw const ReplyException();
}

String _repaired(String s) => s
    .replaceAll(RegExp('[“”]'), '"')
    .replaceAll(RegExp('[‘’]'), "'")
    .replaceAllMapped(RegExp(r',\s*([}\]])'), (m) => m[1]!) // a comma after the last item
    .replaceAll(RegExp(r'(?<=[}\]"\d])\s*\n\s*(?=")'), ',\n'); // a missing one between two lines

Map<String, Object?> mapOrEmpty(Object? v) => v is Map ? v.cast<String, Object?>() : const {};
List<Map<String, Object?>> mapsIn(Object? v) => [for (final e in v is List ? v : const []) if (e is Map) e.cast<String, Object?>()];

/// [ymin, xmin, ymax, xmax] in thousandths of the page, or null when the AI gave something else.
List<num>? boxIn(Object? v) {
  if (v is! List || v.length != 4 || v.any((e) => e is! num)) return null;
  final b = v.cast<num>();
  return b.every((n) => n >= 0 && n <= 1000) && b[2] > b[0] && b[3] > b[1] ? b : null;
}
