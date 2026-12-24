// Which route a page takes, and which waiting page is read next. Tables of examples, no storage, no network.

import 'dart:convert';
import 'dart:io';

import 'package:cardioreg/capture/model/capture_page.dart';
import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/model/quality.dart';
import 'package:cardioreg/capture/model/read_job.dart';
import 'package:cardioreg/capture/model/writing.dart';
import 'package:cardioreg/capture/reading/read_order.dart';
import 'package:cardioreg/capture/reading/route_policy.dart';
import 'package:flutter_test/flutter_test.dart';

CapturePage _page(CaptureSection s, {int? letters, Writing? choice}) => CapturePage(
      id: 'p',
      sessionId: 's',
      section: s,
      position: 0,
      source: PageSource.scanner,
      look: Look.standard,
      quality: QualityReport.pending,
      state: PageState.added,
      createdAt: DateTime.utc(2026, 12, 24),
      printedLetters: letters,
      writingChoice: choice,
    );

ReadJob _job(String id, CaptureSection s, String route, ReadTier tier,
        {int minute = 0, int position = 0, JobState state = JobState.waiting}) =>
    ReadJob(
      pageId: id,
      sessionId: 's',
      section: s,
      position: position,
      queuedAt: DateTime.utc(2026, 12, 24, 9, minute),
      route: route,
      tier: tier,
      state: state,
    );

void main() {
  final policy = RoutePolicy.builtIn;

  test('the rules file and the built-in copy are the same', () {
    expect(jsonDecode(File(RoutePolicy.assetPath).readAsStringSync()), jsonDecode(RoutePolicy.builtInSource));
  });

  test('a damaged rules file is refused', () {
    for (final bad in [
      '',
      '[]',
      '{}',
      RoutePolicy.builtInSource.replaceFirst('"fast"', '"cheapest"'),
      RoutePolicy.builtInSource.replaceFirst('"icu_flow_sheet": "icu"', '"icu_flow_sheet": "nowhere"'),
    ]) {
      expect(() => RoutePolicy.parse(bad), throwsFormatException, reason: bad);
    }
  });

  test('page to route', () {
    const labs = CaptureSection.labs, history = CaptureSection.history, icu = CaptureSection.icu;
    final cases = <(String, CapturePage, String)>[
      ('a printed report', _page(labs, letters: 548), 'printed'),
      ('a handwritten slip among the lab reports', _page(labs, letters: 178), 'handwritten'),
      ('just enough print', _page(labs, letters: 300), 'printed'),
      ('not quite enough print', _page(labs, letters: 299), 'handwritten'),
      ('not measured: treated as handwritten', _page(labs), 'handwritten'),
      ('notes are usually by hand, so print needs more proof', _page(history, letters: 400), 'handwritten'),
      ('a typed admission form', _page(history, letters: 900), 'printed'),
      ('the user says handwritten', _page(labs, letters: 900, choice: Writing.handwritten), 'handwritten'),
      ('the user says printed', _page(labs, letters: 20, choice: Writing.printed), 'printed'),
      ('an ICU sheet has many printed labels but is always ICU', _page(icu, letters: 2000), 'icu'),
      ('an ICU sheet, whatever was chosen in another section', _page(icu, choice: Writing.printed), 'icu'),
    ];
    for (final (what, page, route) in cases) {
      expect(policy.routeFor(page).name, route, reason: what);
    }
  });

  test('only handwritten and ICU pages start on the strong lane; every route has one second try', () {
    expect(policy.route('printed')!.tier.lane, ReadLane.fast);
    expect(policy.route('handwritten')!.tier.lane, ReadLane.strong);
    expect(policy.route('icu')!.tier.lane, ReadLane.strong);
    for (final r in ['printed', 'handwritten', 'icu']) {
      expect(policy.route(r)!.escalateTo, isNotNull);
    }
  });

  test('strong lane: ICU, then handwritten from every section, then doubtful printed pages', () {
    final jobs = [
      _job('printed again', CaptureSection.labs, 'printed', ReadTier.strong, minute: 0),
      _job('note 2', CaptureSection.history, 'handwritten', ReadTier.strong, minute: 1, position: 1),
      _job('note 1', CaptureSection.history, 'handwritten', ReadTier.strong, minute: 1),
      _job('slip', CaptureSection.labs, 'handwritten', ReadTier.strong, minute: 2),
      _job('icu', CaptureSection.icu, 'icu', ReadTier.strong, minute: 3),
      _job('being read', CaptureSection.icu, 'icu', ReadTier.strong, state: JobState.reading),
      _job('report', CaptureSection.labs, 'printed', ReadTier.fast),
    ];
    List<String> order(ReadLane lane) {
      final left = [...jobs];
      final out = <String>[];
      for (var j = ReadOrder.next(left, lane); j != null; j = ReadOrder.next(left, lane)) {
        out.add(j.pageId);
        left.remove(j);
      }
      return out;
    }

    expect(order(ReadLane.strong), ['icu', 'note 1', 'note 2', 'slip', 'printed again']);
    expect(order(ReadLane.fast), ['report']);
  });
}
