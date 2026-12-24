import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cardioreg/capture/model/capture_page.dart';
import 'package:cardioreg/capture/model/quality.dart';
import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/capture_settings.dart';
import 'package:cardioreg/capture/model/page_cover.dart';
import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/model/read_job.dart';
import 'package:cardioreg/capture/model/section_read.dart';
import 'package:cardioreg/capture/processing/measure.dart';
import 'package:cardioreg/capture/processing/page_processor.dart';
import 'package:cardioreg/capture/processing/pixels.dart';
import 'package:cardioreg/capture/reading/read_queue.dart';
import 'package:cardioreg/capture/reading/read_result.dart';
import 'package:cardioreg/capture/reading/result_merge.dart';
import 'package:cardioreg/capture/reading/route_policy.dart';
import 'package:cardioreg/capture/reading/page_reader.dart';
import 'package:cardioreg/capture/session/capture_controller.dart';
import 'package:cardioreg/capture/sources/sources.dart';
import 'package:cardioreg/capture/store/capture_repository.dart';
import 'package:cardioreg/capture/store/page_vault.dart';
import 'package:cardioreg/capture/store/rows.dart';
import 'package:cardioreg/fields.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cover_fakes.dart';
import 'wait.dart';

Map<String, Object?> fixture(String name) =>
    (jsonDecode(File('test/capture/fixtures/$name.json').readAsStringSync()) as Map).cast<String, Object?>();

class _MemKeys implements VaultKeyStore {
  List<int>? key;
  @override
  Future<List<int>?> read() async => key;
  @override
  Future<void> write(List<int> k) async => key = k;
}

class _FakeProcessor extends PageProcessor {
  const _FakeProcessor();
  @override
  Future<DecodedPage> decode(Uint8List encoded) async => DecodedPage(Pixels(1, 1, 4, Uint8List.fromList([200, encoded[0], 0, 255])), 3000);
  @override
  Future<PageMeasure> measure(DecodedPage page) async => PageMeasure(
      QualityReport.judge(sharpness: 200, brightness: 180, contrast: 50, glare: 0, longSidePx: 3000),
      page.rgba.data[1].toRadixString(16).padLeft(64, '0'));
  @override
  Future<Uint8List> look(DecodedPage page, Look look) async => Uint8List.fromList([page.rgba.data[1]]);
}

/// Reads by returning a fixture; records what it was asked; can be told to fail or to wait.
class _FakeReader implements PageReader {
  final calls = <CaptureSection>[];

  @override
  Future<bool> get isSetUp async => true;

  PageOutcome? next;
  Completer<void>? hold;

  /// Reads paused at [hold]: one per lane at most.
  int held = 0;

  @override
  Future<PageOutcome> read(PageRequest request, {bool Function()? cancelled}) async {
    calls.add(request.section);
    if (hold != null) {
      held++;
      await hold!.future;
      held--;
    }
    return next ?? PageRead(PageAnswer(fixture(request.section == CaptureSection.icu ? 'reading_icu' : 'reading_labs')));
  }
}

void main() {
  setUpAll(() => Fields.loadFromString(File('assets/fields.json').readAsStringSync()));

  group('reader result', () {
    test('values go through the app\'s import parser; evidence explains each', () {
      final r = ReadResult.from(fixture('reading_labs'));
      expect(r.values['hb'], 12.8);
      expect(r.values['coronary_disease'], '3VD');
      expect((r.values['graft_list'] as List).length, 2);
      expect(r.evidenceFor('creatinine').status, Evidence.red);
      expect(r.evidenceFor('creatinine').alternatives.single.$1, 1.4);
      expect(r.evidenceFor('hba1c').status, Evidence.red, reason: 'listed in _uncertain');
      expect(r.evidenceFor('platelets').status, Evidence.green);
      expect(r.evidenceFor('hb').sources.single.asWritten, 'Hb 12.8');
      expect(r.unreadable.single.key, 'albumin');
      expect(r.warnings, hasLength(1));
    });

    test('ICU rows come back unconfirmed, flags point at their photo', () {
      final r = ReadResult.from(fixture('reading_icu'));
      final readings = r.icu!['readings'] as List;
      expect(readings, hasLength(3));
      expect((readings.first as Map)['ok'], false);
      expect(r.icuFlags, hasLength(2));
      expect(r.icuFlags.first.page, 1);
    });

    test('a damaged result opens as empty instead of crashing', () {
      expect(ReadResult.from({'cardioreg': 'nonsense'}).isEmpty, isTrue);
      expect(ReadResult.from(null).isEmpty, isTrue);
    });
  });

  group('new pages after reading', () {
    test('values already there stay; new fields are added; a disagreement turns red', () {
      final old = fixture('reading_labs');
      final added = {
        'cardioreg': {'hb': 11.0, 'albumin': 3.9},
        'evidence': {
          'values': {
            'hb': {'status': 'amber', 'sources': [{'page': 1, 'as_written': 'Hb 11.0'}]},
            'albumin': {'status': 'amber', 'sources': [{'page': 1, 'as_written': 'Alb 3.9'}]},
          },
        },
      };
      final merged = ReadResult.from(ResultMerge.addPages(old, added, 2));
      expect(merged.values['hb'], 12.8);
      expect(merged.values['albumin'], 3.9);
      expect(merged.evidenceFor('hb').status, Evidence.red);
      expect(merged.evidenceFor('hb').alternatives.last.$2, 3, reason: 'page 1 of the new pages = photo 3');
      expect(merged.evidenceFor('albumin').sources.single.page, 3);
    });
  });

  group('queue and checks', () {
    late Directory dir;
    late MemoryCaptureRepository repo;
    late PageVault vault;
    late _FakeReader reader;
    late ReadQueue queue;
    late CaptureController c;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('reading_test');
      repo = MemoryCaptureRepository();
      vault = await PageVault.open(dir, _MemKeys());
      reader = _FakeReader();
      queue = ReadQueue(repo, vault, () => reader, painter: const NoPainter(), retryOffline: const Duration(hours: 1));
      c = CaptureController(caseId: 'case-1', repository: repo, vault: vault, processor: const _FakeProcessor(), queue: queue, finder: const NameFinder());
      await c.load();
      await c.saveSettings(alone);
    });

    /// Waits until page checks and reading are finished, or reading is paused by the test.
    Future<void> settle() => waitUntil(
        () => c.isIdle && (queue.isIdle || (reader.held > 0 && !reader.hold!.isCompleted)), 'page checks and reading');

    tearDown(() async {
      await settle();
      c.dispose();
      queue.dispose();
      await dir.delete(recursive: true);
    });

    IncomingPage page(int n) => IncomingPage(Uint8List.fromList([n, n]), PageSource.scanner);

    test('ICU is read first; a section becomes read with its values to check', () async {
      await c.addPages(CaptureSection.labs, Stream.fromIterable([page(1), page(2)]));
      await c.addPages(CaptureSection.icu, Stream.fromIterable([page(3)]));
      await settle();
      reader.hold = Completer<void>();
      await c.read(CaptureSection.labs);
      await c.read(CaptureSection.icu);
      await settle();
      reader.hold!.complete();
      await settle();
      expect(reader.calls, [CaptureSection.labs, CaptureSection.icu, CaptureSection.labs],
          reason: 'one lab page had already started; ICU goes before the other');
      expect(c.stateOf(CaptureSection.labs), ReadState.read);
      expect(c.valuesOf(CaptureSection.labs)['hb'], 12.8);
      expect(c.toCheckCount(CaptureSection.labs), greaterThan(0));
      expect(c.allRead, isTrue);
      expect(c.isRead(c.pagesIn(CaptureSection.labs).first), isTrue);
    });

    test('several waiting: ICU goes before the others', () async {
      for (final s in [CaptureSection.labs, CaptureSection.echoCath, CaptureSection.icu]) {
        await c.addPages(s, Stream.fromIterable([page(s.index + 10)]));
      }
      await settle();
      reader.hold = Completer<void>();
      await c.read(CaptureSection.operation); // no pages: nothing to read
      await c.read(CaptureSection.labs);
      await settle();
      await c.read(CaptureSection.echoCath);
      await c.read(CaptureSection.icu);
      reader.hold!.complete();
      await settle();
      expect(reader.calls.skip(1).toList(), [CaptureSection.icu, CaptureSection.echoCath]);
    });

    test('confirm all, a changed value, a removed value', () async {
      await c.addPages(CaptureSection.labs, Stream.fromIterable([page(1)]));
      await settle();
      await c.read(CaptureSection.labs);
      await settle();
      const s = CaptureSection.labs;
      await c.confirm(s, ['hb', 'platelets']);
      await c.setValue(s, 'creatinine', 1.4);
      await c.removeValue(s, 'hba1c');
      expect(c.confirmedOf(s), containsAll(['hb', 'platelets', 'creatinine']));
      expect(c.valuesOf(s)['creatinine'], 1.4);
      expect(c.valuesOf(s).containsKey('hba1c'), isFalse);
      // The reader's own result is never changed.
      expect(c.resultOf(s)!.values['creatinine'], 1.3);
    });

    test('pages added after reading: only they are read, the rest stays', () async {
      await c.addPages(CaptureSection.labs, Stream.fromIterable([page(1), page(2)]));
      await settle();
      await c.read(CaptureSection.labs);
      await settle();
      await c.confirm(CaptureSection.labs, ['hb']);
      await c.addPages(CaptureSection.labs, Stream.fromIterable([page(3)]));
      await settle();
      expect(c.newPagesIn(CaptureSection.labs), hasLength(1));
      expect(c.allRead, isFalse);
      await c.read(CaptureSection.labs);
      await settle();
      expect(reader.calls, hasLength(3), reason: 'two pages, then only the new one');
      expect(c.newPagesIn(CaptureSection.labs), isEmpty);
      expect(c.confirmedOf(CaptureSection.labs), contains('hb'));
    });

    test('no internet: the section waits for internet; no reader: says so', () async {
      await c.addPages(CaptureSection.labs, Stream.fromIterable([page(1)]));
      await settle();
      reader.next = const PageFailed(ReadFailure.offline, 'no internet');
      await c.read(CaptureSection.labs);
      await settle();
      expect(c.stateOf(CaptureSection.labs), ReadState.failed);
      expect(c.readOf(CaptureSection.labs)!.failure, ReadFailure.offline);
      expect(await const NotSetUpReader().isSetUp, isFalse);
    });

    test('covers: agreed with once, thrown away when the photo is turned or taken again', () async {
      await c.saveSettings(CaptureSettings.defaults);
      await c.addPages(CaptureSection.labs, Stream.fromIterable([page(1)]));
      await settle();
      CapturePage p() => c.pagesIn(CaptureSection.labs).single;
      expect((p().cover!.nameFound, p().cover!.checked), (true, false));
      expect(c.pagesToCover([CaptureSection.labs]), hasLength(1));

      await c.setCover(p().id, const [CoverBox(10, 10, 500, 60)]);
      expect(p().cover!.boxes, const [CoverBox(10, 10, 500, 60)]);
      expect(c.pagesToCover([CaptureSection.labs]), isEmpty);

      await c.rotatePage(p().id);
      await settle();
      expect(p().cover!.checked, isFalse, reason: 'the boxes no longer lie on the name');
      expect(c.pagesToCover([CaptureSection.labs]), hasLength(1));

      await c.setCover(p().id, const []);
      await c.replacePage(p().id, page(9));
      await settle();
      expect(p().cover!.checked, isFalse);
    });

    test('cancel takes a waiting section out of the line', () async {
      await c.addPages(CaptureSection.labs, Stream.fromIterable([page(1)]));
      await c.addPages(CaptureSection.discharge, Stream.fromIterable([page(2)]));
      await settle();
      reader.hold = Completer<void>();
      await c.read(CaptureSection.labs);
      await settle();
      await c.read(CaptureSection.discharge);
      await c.cancelRead(CaptureSection.discharge);
      reader.hold!.complete();
      await settle();
      expect(c.stateOf(CaptureSection.discharge), ReadState.notRead);
      expect(reader.calls, hasLength(1));
    });


    test('hand-off: all sections together, confirmed keep their tick, red stays unsure, sources named', () async {
      await c.addPages(CaptureSection.labs, Stream.fromIterable([page(1)]));
      await c.addPages(CaptureSection.icu, Stream.fromIterable([page(2)]));
      await settle();
      await c.read(CaptureSection.labs);
      await c.read(CaptureSection.icu);
      await settle();
      await c.confirm(CaptureSection.labs, ['hb']);
      final h = c.handoff();
      expect(h.result.values['hb'], 12.8);
      expect(h.confirmed, {'hb'});
      expect(h.result.uncertain, containsAll(['creatinine', 'hba1c']));
      expect(h.sources['hb'], 'Lab reports, photo 1: “Hb 12.8”');
      expect((h.result.icu!['readings'] as List), hasLength(3));
      expect(h.photos, 2);
      expect(h.intro, contains('2 sections'));
    });

    test('hand-off: two sections disagree, the confirmed one is kept and the doctor is told', () async {
      await c.addPages(CaptureSection.labs, Stream.fromIterable([page(1)]));
      await c.addPages(CaptureSection.discharge, Stream.fromIterable([page(2)]));
      await settle();
      await c.read(CaptureSection.labs);
      await c.read(CaptureSection.discharge);
      await settle();
      await c.setValue(CaptureSection.discharge, 'hb', 11.9);
      final h = c.handoff();
      expect(h.result.values['hb'], 11.9);
      expect(h.confirmed, contains('hb'));
      expect(h.result.problems.join(), contains('Haemoglobin'));
    });

    test('after the values are added, photos and the session are gone', () async {
      await c.addPages(CaptureSection.labs, Stream.fromIterable([page(1), page(2)]));
      await settle();
      final files = [for (final p in c.pages) p.originalFile];
      final deleted = await c.finishAfterReview();
      expect(deleted, 2);
      expect(c.total, 0);
      for (final f in files) {
        expect(await vault.has(f), isFalse);
      }
      expect(await repo.allSessions(), isEmpty);
    });

    test('ICU checks in the grid are kept when unchecked rows are read again', () async {
      await c.addPages(CaptureSection.icu, Stream.fromIterable([page(1)]));
      await settle();
      await c.read(CaptureSection.icu);
      await settle();
      final icu = c.icuOf(CaptureSection.icu)!;
      final rows = [for (final r in icu['readings'] as List) {...(r as Map).cast<String, Object?>(), 'ok': true}];
      await c.setIcu(CaptureSection.icu, {...icu, 'readings': rows});
      expect(c.toCheckCount(CaptureSection.icu), lessThan(5));
      final after = c.icuOf(CaptureSection.icu)!;
      expect((after['readings'] as List).every((r) => (r as Map)['ok'] == true), isTrue);
    });

    test('an ICU row deleted or moved in the grid is not brought back by the reading', () async {
      await c.addPages(CaptureSection.icu, Stream.fromIterable([page(1)]));
      await settle();
      await c.read(CaptureSection.icu);
      await settle();
      List<Object?> times() => [for (final r in c.icuOf(CaptureSection.icu)!['readings'] as List) (r as Map)['t']];
      final icu = c.icuOf(CaptureSection.icu)!;
      final rows = [for (final r in icu['readings'] as List) (r as Map).cast<String, Object?>()];
      expect(rows.length, greaterThan(1));
      final moved = {...rows.last, 't': '2020-01-02 03:00'};
      await c.setIcu(CaptureSection.icu, {...icu, 'readings': [...rows.sublist(1, rows.length - 1), moved]});
      expect(times(), hasLength(rows.length - 1));
      expect(times(), isNot(contains(rows.first['t'])));
      expect(times(), isNot(contains(rows.last['t'])));
      expect(times(), contains('2020-01-02 03:00'));
    });
  });

  test('a section reading survives a save and load', () {
    final r = SectionRead(
      sessionId: 's1',
      section: CaptureSection.labs,
      state: ReadState.failed,
      updatedAt: DateTime.utc(2026, 12, 17),
      failure: ReadFailure.busy,
      failureText: 'the reader was busy',
      result: fixture('reading_labs'),
      edits: {'hb': 12.1, 'hba1c': null},
      confirmed: {'hb'},
      readPageIds: ['p1', 'p2'],
    );
    final back = Rows.sectionReadFrom(Rows.sectionRead(r));
    expect(back.failure, ReadFailure.busy);
    expect(back.edits, {'hb': 12.1, 'hba1c': null});
    expect(back.confirmed, {'hb'});
    expect(back.readPageIds, ['p1', 'p2']);
    expect((back.result!['cardioreg'] as Map)['hb'], 12.8);
  });
}
