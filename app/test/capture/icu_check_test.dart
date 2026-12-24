// The rules of the ICU check, on the made-up sheet of the design. Each of these was once wrong and changed or lost a
// value without a word.
import 'dart:convert';
import 'dart:io';

import 'package:cardioreg/capture/reading/read_result.dart';
import 'package:cardioreg/capture/ui/icu_check.dart';
import 'package:cardioreg/data/icu.dart';
import 'package:cardioreg/fields.dart';
import 'package:cardioreg/features/icu/icu_sheets.dart' show icuExact;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ReadResult read;
  late IcuCheck check;

  setUp(() {
    Fields.loadFromString(File('assets/fields.json').readAsStringSync());
    read = ReadResult.from((jsonDecode(File('test/capture/fixtures/design_icu.json').readAsStringSync()) as Map).cast<String, Object?>());
    check = IcuCheck(read.icu!, read.icuRows);
  });

  test('values are shown and saved exactly as read, not rounded', () {
    expect(icuExact(7.31), '7.31');
    expect(icuExact(88.0), '88');
    expect(icuExact(null), '');
  });

  test('two blood products at the same time stay two events', () {
    final stay = {
      'events': [
        {'t': '2026-11-10 14:00', 'type': 'blood', 'product': 'PRBC', 'amount': 1},
        {'t': '2026-11-10 14:00', 'type': 'blood', 'product': 'FFP', 'amount': 2},
      ],
    };
    final events = mergeIcu(null, stay, defaultStrengths()).icu['events'] as List;
    expect([for (final e in events) (e as Map)['product']], unorderedEquals(['PRBC', 'FFP']));
  });

  test('"I checked all" confirms only the open tab, and never a red row', () {
    final red = check.looks(IcuTab.hourly).map((l) => l.row['t']).toSet();
    expect(red, isNotEmpty);
    final after = IcuCheck(check.confirmAll(IcuTab.hourly), read.icuRows);
    for (final r in after.rows(IcuTab.hourly)) {
      expect(r['ok'] == false, red.contains(r['t']), reason: '${r['t']}');
    }
    for (final tab in [IcuTab.events, IcuTab.labs, IcuTab.fluids]) {
      expect(after.toCheck(tab), check.toCheck(tab), reason: tab.title);
    }
  });

  test('a value outside the usual range is red even when the reader was sure', () {
    expect(check.looks(IcuTab.hourly).where((l) => l.word == 'Out of range'), isNotEmpty);
  });
}
