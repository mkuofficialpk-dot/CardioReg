// An AI's answer to values with their proof. The two answers are the reader lab's made-up ones, with its planted mistakes.

import 'dart:convert';
import 'dart:io';

import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/case_facts.dart';
import 'package:cardioreg/capture/model/read_job.dart';
import 'package:cardioreg/capture/reading/read_result.dart';
import 'package:cardioreg/capture/reading/section_assembler.dart';
import 'package:cardioreg/fields.dart';
import 'package:cardioreg/reader/icu_packager.dart';
import 'package:cardioreg/reader/page_packager.dart';
import 'package:cardioreg/reader/reading_rules.dart';
import 'package:cardioreg/reader/reply.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> reply(String name) => readReply(File('test/fixtures/$name.json').readAsStringSync());

Map<String, Object?> field(String key, String value, {String? written, bool unsure = false}) =>
    {'key': key, 'value': value, 'as_written': written ?? '$key $value', if (unsure) 'unsure': true};

void main() {
  late ReadingRules rules;
  late PagePackager packager;
  setUpAll(() async {
    Fields.loadFromString(File('assets/fields.json').readAsStringSync());
    rules = await ReadingRules.load((p) => File(p).readAsString());
    packager = PagePackager(rules);
  });

  ReadResult labs(List<Map<String, Object?>> fields, {String? date}) =>
      ReadResult.from(packager.pack(CaptureSection.labs, {'fields': fields, if (date != null) 'report_date': date}).result);

  group('the question', () {
    test('no page is ever asked for a name or number of the patient, nor for what the app works out', () {
      for (final s in CaptureSection.values) {
        final keys = {for (final f in rules.fieldsFor(s)) f.k};
        expect(keys.intersection({'mrn', 'name', 'guardian', 'phone'}), isEmpty, reason: s.id);
        expect(keys.where((k) => Fields.byKey[k]!.isCalc), isEmpty, reason: s.id);
        final q = rules.question(s);
        expect(q.words, isNot(contains(RegExp(r'\{(page_label|extra|fields|WHAT)\}'))), reason: 'every gap is filled');
        expect(q.words, contains('Never return the patient'));
      }
    });

    test('a section with two kinds of page asks for both; an ICU sheet only for its table', () {
      final operation = {for (final f in rules.fieldsFor(CaptureSection.operation)) f.section};
      expect(operation, containsAll(['op', 'cpb', 'cabg']));
      expect(rules.fieldsFor(CaptureSection.icu), isEmpty);
      expect(rules.question(CaptureSection.icu).schema['required'], ['icu']);
      expect(rules.icuCheck.words, contains('KNOWN LAYOUT'));
    });
  });

  group('single values', () {
    test('the lab\'s report: values, proof, place and doubts', () {
      final a = packager.pack(CaptureSection.labs, reply('reply_labs'), by: 'Gemini');
      final r = ReadResult.from(a.result);
      expect(r.values, {'hb': 11.8, 'tlc': 8.4, 'platelets': 245, 'creatinine': 1.8, 'hba1c': 7.9, 'bilirubin': 0.8, 'inr_preop': 1.1});
      expect(r.evidenceFor('hb').status, Evidence.amber);
      expect(r.evidenceFor('hb').sources.single.asWritten, 'Haemoglobin 11.8 g/dL');
      expect(r.evidenceFor('hb').sources.single.box, [170, 60, 195, 640]);
      expect(r.evidenceFor('hba1c').status, Evidence.red, reason: 'the AI was not sure');
      expect(jsonEncode(a.result), isNot(contains('XXXXXX')), reason: 'the MR number it returned is dropped');
      expect(a.doubts, isEmpty);
    });

    test('units are converted in code and thousands are read right', () {
      final r = labs([field('tlc', '11,200', written: 'TLC 11,200 /cmm'), field('platelets', '221000')]);
      expect(r.values, {'tlc': 11.2, 'platelets': 221});
    });

    test('a value that looks wrong is kept as read and marked', () {
      final r = labs([field('creatinine', '120'), field('hb', '36', written: 'HCT 36 %'), field('albumin', '3.6', written: ' ')]);
      expect(r.values['creatinine'], 120);
      for (final k in ['creatinine', 'hb', 'albumin']) {
        expect(r.evidenceFor(k).status, Evidence.red, reason: k);
        expect(r.evidenceFor(k).reasons, isNotEmpty, reason: k);
      }
    });

    test('what can\'t be placed is left out and said', () {
      final r = labs([field('hb', 'about 12'), field('shoe_size', '9'), field('lvef', '45'), field('mrn', '240871')]);
      expect(r.values, isEmpty);
      expect(r.problems.join(' '), allOf(contains('not a clear number'), contains('shoe_size'), isNot(contains('240871'))));
    });

    test('lists keep their rows', () {
      final a = packager.pack(CaptureSection.operation, {
        'fields': [field('grafts', '3')],
        'lists': [
          {'key': 'graft_list', 'rows': [{'conduit': 'LIMA', 'target': 'LAD', 'box': [100, 100, 120, 400]}, {'conduit': 'SVG', 'target': 'OM', 'box': [130, 90, 150, 380]}]},
        ],
      });
      final r = ReadResult.from(a.result);
      expect((r.values['graft_list'] as List).length, 2);
      expect(r.evidenceFor('graft_list').sources.single.box, [100, 90, 150, 400]);
      expect(r.evidenceFor('grafts').reasons.single, '2 grafts are listed');
    });

    test('nothing read, or mostly unsure: worth a second try', () {
      expect(packager.pack(CaptureSection.labs, const {'fields': <Object?>[]}).doubts, isNotEmpty);
      final unsure = [for (final k in ['hb', 'creatinine', 'albumin']) field(k, '3', unsure: true)];
      expect(packager.pack(CaptureSection.labs, {'fields': unsure}).doubts, isNotEmpty);
    });
  });

  group('several lab reports', () {
    PageAnswer report(String? date, String creatinine) =>
        packager.pack(CaptureSection.labs, {'fields': [field('creatinine', creatinine)], if (date != null) 'report_date': date});
    ReadResult together(List<PageAnswer?> pages, {String surgery = '2026-12-05'}) =>
        ReadResult.from(const DatedAssembler().assemble(CaptureSection.labs, pages, CaseDates(surgery: surgery)));

    test('before surgery: the latest one; after: the highest is the peak', () {
      final r = together([report('07/12/2026', '1.9'), report('01-Dec-2026 09:15 AM', '1.2'), report('4/12/26', '1.3'), report('08/12/2026', '1.6')]);
      expect(r.values, {'creatinine': 1.3, 'peak_creatinine': 1.9});
      expect(r.evidenceFor('creatinine').status, Evidence.amber, reason: 'another day may differ');
      expect(r.evidenceFor('creatinine').sources.single.page, 3);
      expect(r.evidenceFor('peak_creatinine').sources.single.page, 1);
    });

    test('a result from after surgery is never stored as the one from before', () {
      final r = together([report('07/12/2026', '1.9')]);
      expect(r.values, {'peak_creatinine': 1.9});
      expect(r.problems.single, contains('Left empty'));
    });

    test('a report without a date that differs has to be looked at', () {
      final r = together([report(null, '1.7'), report('01/12/2026', '1.2')]);
      expect(r.values['creatinine'], 1.2);
      expect(r.evidenceFor('creatinine').status, Evidence.red);
      expect(r.evidenceFor('creatinine').alternatives.single, (1.7, 1));
    });

    test('without the date of surgery the first one stays and a different one is shown', () {
      final r = together([report('01/12/2026', '1.2'), null, report('07/12/2026', '1.9')], surgery: '');
      expect(r.values, {'creatinine': 1.2});
      expect(r.evidenceFor('creatinine').status, Evidence.red);
      expect(r.unreadable.single.page, 2);
    });
  });

  group('an ICU sheet', () {
    ReadResult icu(Map<String, Object?> sheet, {CaseDates dates = CaseDates.none}) =>
        ReadResult.from(packager.pack(CaptureSection.icu, {'icu': sheet}, dates: dates).result);
    Map<String, List<String>> cells(ReadResult r, int i) => r.icuRows[i].cells;

    test('the lab\'s sheet: hours, drugs and what the AI was unsure of', () {
      final r = ReadResult.from(packager.pack(CaptureSection.icu, reply('reply_icu')).result);
      final hours = r.icu!['readings'] as List;
      expect(hours.first, {'t': '2026-12-05T12:00', 'ok': false, 'hr': 110, 'sbp': 112, 'dbp': 58, 'urine': 120, 'drain': 40, 'drugs': {'norad': 4}});
      expect(cells(r, 1), {'urine': ['the reader was not sure']});
      expect(r.icuRows.first.box, [120, 200, 760, 320]);
      expect(r.icuRows.first.status, Evidence.amber);
    });

    test('bare hours go on the sheet\'s day; after midnight is the next one', () {
      final r = icu({
        'sheet_date': '05/12/26',
        'readings': [
          {'t': '23', 'hr': '90'},
          {'t': '0200', 'hr': '88', 'sbp': '120/70'},
        ],
      });
      expect([for (final h in r.icu!['readings'] as List) (h as Map)['t']], ['2026-12-05T23:00', '2026-12-06T02:00']);
      expect((r.icu!['readings'] as List).last, containsPair('dbp', 70));
      expect(r.icuFlags, isEmpty);
    });

    test('no date on the sheet: the day of surgery, and every hour says so', () {
      final r = icu({'readings': [{'t': '08:00', 'hr': '90'}]}, dates: const CaseDates(surgery: '2026-12-05'));
      expect(r.icuFlags.single.reasons.single, contains('no date is written'));
    });

    test('checks mark the cell, and change nothing', () {
      final r = icu({
        'sheet_date': '05/12/2026',
        'weight': '70',
        'readings': [
          {'t': '2026-12-05 08:00', 'hr': '900', 'sbp': '60', 'dbp': '80', 'v': 'T', 'support': 'RA', 'drugs': [{'drug': 'Nor-Adr', 'ml_h': '95'}]},
          {'t': '2026-12-08 08:00', 'hr': '90'},
        ],
      });
      expect(cells(r, 0).keys, containsAll(['hr', 'sbp', 'dbp', 'v', 'drug:norad']));
      expect((r.icu!['readings'] as List).first, containsPair('hr', 900));
      expect(cells(r, 1)['*']!.join(' '), allOf(contains('wrong date'), contains('72 hours')));
    });

    test('hours that don\'t add up to the shift total', () {
      final r = icu({
        'sheet_date': '05/12/2026',
        'readings': [for (var h = 7; h < 15; h++) {'t': '$h:00', 'urine': '50'}],
        'fluids': [{'date': '05/12/2026', 'shift': '7-15', 'out_urine': '900', 'box': [1, 2, 3, 4]}],
      });
      final f = r.icuFlags.single;
      expect((f.list, f.cells.keys.single), ('fluids', 'out_urine'));
      expect(f.box, [1, 2, 3, 4]);
    });

    test('"Extubated" in the support row is an event; an unknown drug and a repeated hour are said', () {
      final r = icu({
        'sheet_date': '05/12/2026',
        'readings': [
          {'t': '09:00', 'support': 'Extubated', 'hr': '80'},
          {'t': '09:00', 'hr': '82'},
          {'t': '10:00', 'hr': '84', 'drugs': [{'drug': 'Sugar', 'ml_h': '2'}]},
          {'t': '11:00', 'hr': null, 'drugs': <Object?>[]},
        ],
      });
      expect((r.icu!['events'] as List).single, containsPair('type', 'extubated'));
      expect(r.problems.join(' '), allOf(contains('same hour'), contains('Sugar'), contains('1 hour column')));
      expect(r.icu!['readings'], hasLength(2));
    });

    test('a second AI: agreement is green, a difference is red in that cell', () {
      final first = {
        'icu': {
          'sheet_date': '05/12/2026',
          'readings': [
            {'t': '08:00', 'hr': '90', 'urine': '50', 'drugs': [{'drug': 'Adrenaline', 'ml_h': '3'}]},
            {'t': '09:00', 'hr': '92', 'urine': '50', 'drugs': [{'drug': 'Adrenaline', 'ml_h': '3'}]},
            {'t': '10:00', 'hr': '94'},
          ],
        },
      };
      final second = IcuPackager(rules).packCheck({
        'date': null,
        'hours': [
          ['8', '90', null, null, null, null, null, null, '50', null],
          ['09:00', '92', null, null, null, null, null, null, '60', null],
        ],
        'drugs': [['08:00', 'Adr', '3'], ['09', 'Adr', '5']],
      });
      final r = ReadResult.from(packager.pack(CaptureSection.icu, first, second: second, secondBy: 'Mistral').result);
      expect([for (final h in r.icuRows) h.status], [Evidence.green, Evidence.red, Evidence.amber]);
      expect(cells(r, 1), {'urine': ['Mistral read urine 60'], 'drug:adr': ['Mistral read Adrenaline 5']});
    });

    test('times without values is no reading', () {
      final a = packager.pack(CaptureSection.icu, {'icu': {'sheet_date': '05/12/2026', 'readings': [{'t': '08:00', 'hr': null}]}});
      expect(a.doubts, ['no hourly values came back']);
    });
  });

  test('small mistakes in the JSON are repaired, anything else is refused', () {
    expect(readReply('<think>{no}</think>Here:\n```json\n{"a": [1, 2,],}\n```'), {'a': [1, 2]});
    for (final bad in ['', 'sorry, I can\'t', '{"a": ', '[1]']) {
      expect(() => readReply(bad), throwsA(isA<ReplyException>()), reason: bad);
    }
  });

  test('an answer full of nonsense never stops the app', () {
    for (final s in CaptureSection.values) {
      for (final junk in <Map<String, Object?>>[
        {'fields': 'x', 'icu': 3, 'lists': {}, 'unreadable': [1]},
        {'fields': [null, 1, {'key': 1, 'value': []}, {'key': 'hb', 'value': {}, 'box': ['a']}], 'icu': {'readings': [{'t': 1}, 3], 'events': [{}], 'labs': [{'t': 'x'}], 'fluids': [{}], 'strengths': [{}]}},
        {'icu': {'readings': 'x', 'events': 4, 'fluids': {}, 'arrival': [], 'weight': {}}},
      ]) {
        ReadResult.from(packager.pack(s, junk).result).icuRows;
      }
    }
  });
}
