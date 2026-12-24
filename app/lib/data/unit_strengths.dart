import 'dart:convert';

import 'icu.dart';
import 'prefs.dart';

/// The unit's usual drug strengths (Settings › ICU drugs). New ICU records copy them; records already started keep
/// their own.
Future<Map<String, double>> unitStrengths() async {
  try {
    final raw = await Prefs.get('icu_strengths');
    if (raw == null) return defaultStrengths();
    return defaultStrengths((jsonDecode(raw) as Map).map((k, v) => MapEntry(k.toString(), (v as num).toDouble())));
  } catch (_) {
    return defaultStrengths();
  }
}

Future<void> saveUnitStrengths(Map<String, double> strengths) => Prefs.set('icu_strengths', jsonEncode(strengths));
