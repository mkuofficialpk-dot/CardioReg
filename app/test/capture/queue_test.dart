// The two-lane reading queue: what runs beside what, what waits, and what is kept when something fails.
//
// Pages are single bytes: the letter count of page n is n * 10, so page 5 is handwritten and page 90 is printed.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cardioreg/capture/model/capture_page.dart';
import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/capture_session.dart';
import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/model/page_cover.dart';
import 'package:cardioreg/capture/model/quality.dart';
import 'package:cardioreg/capture/model/read_job.dart';
import 'package:cardioreg/capture/model/section_read.dart';
import 'package:cardioreg/capture/model/writing.dart';
import 'package:cardioreg/capture/reading/page_reader.dart';
import 'package:cardioreg/capture/reading/read_queue.dart';
import 'package:cardioreg/capture/reading/read_result.dart';
import 'package:cardioreg/capture/store/capture_repository.dart';
import 'package:cardioreg/capture/store/page_vault.dart';
import 'package:cardioreg/fields.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cover_fakes.dart';
import 'wait.dart';

class _MemKeys implements VaultKeyStore {
  List<int>? key;
  @override
  Future<List<int>?> read() async => key;
  @override
  Future<void> write(List<int> k) async => key = k;
}

/// Every read waits until the test answers it.
class _Reader implements PageReader {
  final open = <int, Completer<PageOutcome>>{};
  final log = <(int, ReadTier)>[];

  @override
  Future<bool> get isSetUp async => true;

  /// Answers at once when set.
  PageOutcome Function(int page, ReadTier tier)? auto;

  @override
  Future<PageOutcome> read(PageRequest request, {bool Function()? cancelled}) {
    final n = request.page.jpeg.first;
    log.add((n, request.tier));
    final now = auto;
    if (now != null) return Future.value(now(n, request.tier));
    return (open[n] = Completer()).future;
  }

  void answer(int page, PageOutcome o) => open.remove(page)!.complete(o);
}

PageRead _ok(int page, {List<String> doubts = const [], num? value}) => PageRead(PageAnswer({
      'cardioreg': {'hb': value ?? 12},
      'evidence': {
        'values': {
          'hb': {'status': 'amber', 'sources': [{'page': 1, 'as_written': 'from $page'}]},
        },
      },
    }, doubts: doubts));

const _busy = PageFailed(ReadFailure.busy, 'the reader was busy');

void main() {
  setUpAll(() => Fields.loadFromString(File('assets/fields.json').readAsStringSync()));

  const labs = CaptureSection.labs, icu = CaptureSection.icu, echo = CaptureSection.echoCath;
  late Directory dir;
  late MemoryCaptureRepository repo;
  late PageVault vault;
  late _Reader reader;
  late ReadQueue queue;

  ReadQueue newQueue({List<Duration> busyWaits = const [Duration.zero, Duration.zero]}) => ReadQueue(
        repo, vault, () => reader,
        finder: NameFinder((page) => page.first * 10), painter: const NoPainter(), busyWaits: busyWaits, retryOffline: const Duration(milliseconds: 20), //
      );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('queue_test');
    repo = MemoryCaptureRepository();
    vault = await PageVault.open(dir, _MemKeys());
    reader = _Reader();
    queue = newQueue();
    final now = DateTime.utc(2026, 12, 24);
    await repo.saveSession(CaptureSession(id: 's', caseId: 'c', createdAt: now, updatedAt: now));
  });
  tearDown(() async {
    queue.dispose();
    await dir.delete(recursive: true);
  });

  Future<void> add(CaptureSection s, List<int> pages) async {
    final start = (await repo.pages('s')).where((p) => p.section == s).length;
    for (final (i, n) in pages.indexed) {
      final p = CapturePage(
        id: 'p$n',
        sessionId: 's',
        section: s,
        position: start + i,
        source: PageSource.scanner,
        look: Look.standard,
        quality: QualityReport.pending,
        state: PageState.added,
        createdAt: DateTime.utc(2026, 12, 24),
        cover: const PageCover([], checked: true),
      );
      await repo.savePages([p]);
      await vault.put(p.originalFile, Uint8List.fromList([n]));
    }
  }

  Future<SectionRead> section(CaptureSection s) async =>
      (await repo.sectionReads('s')).firstWhere((r) => r.section == s, orElse: () => SectionRead.initial('s', s, DateTime.utc(2026)));
  Future<void> untilReading(Set<int> pages) =>
      waitUntil(() => reader.open.length == pages.length && reader.open.keys.toSet().containsAll(pages), 'reading $pages');
  Future<void> untilState(CaptureSection s, ReadState state) async {
    final watch = Stopwatch()..start();
    while ((await section(s)).state != state) {
      if (watch.elapsed > const Duration(seconds: 10)) fail('$s never became $state: ${(await section(s)).state}');
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    await waitUntil(() => queue.isIdle || reader.open.isNotEmpty, 'the queue to rest');
  }

  test('a section splits: handwritten on the strong model, printed beside it on the fast one', () async {
    await add(labs, [5, 90, 91]);
    await queue.enqueue('s', labs);
    await untilReading({5, 90});
    expect(reader.log, containsAll([(5, ReadTier.strong), (90, ReadTier.fast)]));
    // Print moves on while the handwritten page is still being read.
    reader.answer(90, _ok(90));
    await untilReading({5, 91});
    reader.answer(91, _ok(91));
    await waitUntil(() => queue.progress('s', labs) == (2, 3), 'two of three pages');
    expect((await section(labs)).state, ReadState.reading, reason: 'the handwritten page is not back yet');
    reader.answer(5, _ok(5));
    await untilState(labs, ReadState.read);
    expect((await section(labs)).readPageIds, ['p5', 'p90', 'p91'], reason: 'page order, not finishing order');
    expect(await repo.readJobs(), isEmpty);
    expect(queue.progress('s', labs), isNull);
  });

  test('handwritten pages of every section go before a doubtful printed page', () async {
    await add(labs, [90, 5]);
    await add(echo, [6]);
    await add(icu, [7]);
    await queue.enqueue('s', labs);
    await untilReading({90, 5});
    reader.answer(90, _ok(90, doubts: ['many unsure values']));
    await queue.enqueue('s', echo);
    await queue.enqueue('s', icu);
    for (final n in [5, 7, 6, 90]) {
      await untilReading({n});
      reader.answer(n, _ok(n));
    }
    await untilState(labs, ReadState.read);
    expect([for (final (n, t) in reader.log) if (t.lane == ReadLane.strong) n], [5, 7, 6, 90]);
  });

  test('a doubtful page is read once more, never twice; the better answer stays', () async {
    await add(labs, [90, 5]);
    reader.auto = (n, tier) => tier == ReadTier.fast
        ? _ok(n, doubts: ['a'], value: 9)
        : _ok(n, doubts: ['a', 'b'], value: tier == ReadTier.strongOther ? 11 : 10);
    await queue.enqueue('s', labs);
    await untilState(labs, ReadState.read);
    expect(reader.log, unorderedEquals([
      (90, ReadTier.fast), (90, ReadTier.strong), (5, ReadTier.strong), (5, ReadTier.strongOther), //
    ]));
    final r = ReadResult.from((await section(labs)).result);
    expect(r.values['hb'], 9, reason: 'page 1: the first answer had fewer doubts');
    expect(r.evidenceFor('hb').alternatives.single, (11, 2), reason: 'page 2: a tie takes the second answer');
  });

  test('the strong model is used up: printed sections finish, handwritten ones offer Retry', () async {
    await add(labs, [90, 91]);
    await add(echo, [92, 5]);
    reader.auto = (n, tier) => tier.lane == ReadLane.strong ? _busy : _ok(n);
    await queue.enqueue('s', echo);
    await queue.enqueue('s', labs);
    await untilState(labs, ReadState.read);
    await untilState(echo, ReadState.failed);
    expect((await section(echo)).failure, ReadFailure.busy);
    expect(reader.log.where((x) => x.$1 == 5), hasLength(3), reason: 'first try and two rests, then it stops');

    // Retry reads only what is missing.
    reader.log.clear();
    reader.auto = (n, _) => _ok(n);
    await queue.enqueue('s', echo);
    await untilState(echo, ReadState.read);
    expect(reader.log, [(5, ReadTier.strong)]);
    expect((await section(echo)).readPageIds, ['p92', 'p5']);
  });

  test('a doubtful printed page keeps its first answer when the strong model is used up', () async {
    await add(labs, [90]);
    reader.auto = (n, tier) => tier.lane == ReadLane.strong ? _busy : _ok(n, doubts: ['a']);
    await queue.enqueue('s', labs);
    await untilState(labs, ReadState.read);
    expect((await section(labs)).readPageIds, ['p90']);
  });

  test('one page cannot be read: the others are kept and the doctor is told which', () async {
    await add(labs, [90, 91]);
    reader.auto = (n, _) => n == 90 ? const PageFailed(ReadFailure.other, 'broken') : _ok(n);
    await queue.enqueue('s', labs);
    await untilState(labs, ReadState.read);
    final r = ReadResult.from((await section(labs)).result);
    expect((r.unreadable.single.what, r.unreadable.single.page), ('The whole page', 1));
    expect(r.evidenceFor('hb').sources.single.page, 2);
  });

  test('no page can be read: the section failed', () async {
    await add(labs, [90]);
    reader.auto = (_, __) => const PageFailed(ReadFailure.other, 'broken');
    await queue.enqueue('s', labs);
    await untilState(labs, ReadState.failed);
    expect((await section(labs)).failureText, 'broken');
  });

  test('no internet: it carries on by itself when internet is back', () async {
    await add(labs, [90, 5]);
    var online = false;
    reader.auto = (n, _) => online ? _ok(n) : const PageFailed(ReadFailure.offline, 'no internet');
    await queue.enqueue('s', labs);
    await untilState(labs, ReadState.failed);
    expect((await section(labs)).failure, ReadFailure.offline);
    online = true;
    await untilState(labs, ReadState.read);
  });

  test('the app closes half way: pages already read are not read again', () async {
    await add(labs, [5, 90]);
    await queue.enqueue('s', labs);
    await untilReading({5, 90});
    reader.answer(90, _ok(90));
    await waitUntil(() => queue.progress('s', labs) == (1, 2), 'one of two pages');
    queue.dispose();

    reader = _Reader()..auto = (n, _) => _ok(n);
    queue = newQueue();
    await queue.resume();
    await untilState(labs, ReadState.read);
    expect(reader.log, [(5, ReadTier.strong)]);
  });

  test('a section put in line by an older version of the app is read', () async {
    await add(labs, [90]);
    await repo.saveSectionRead((await section(labs)).copyWith(state: ReadState.waiting));
    reader.auto = (n, _) => _ok(n);
    await queue.resume();
    await untilState(labs, ReadState.read);
  });

  test('cancel while both lanes read: a late answer changes nothing, and it can be read again', () async {
    await add(labs, [5, 90]);
    await queue.enqueue('s', labs);
    await untilReading({5, 90});
    await queue.cancel('s', labs);
    expect((await section(labs)).state, ReadState.notRead);
    reader.answer(5, _ok(5));
    reader.answer(90, _ok(90));
    await waitUntil(() => queue.isIdle, 'the queue to rest');
    expect((await section(labs)).state, ReadState.notRead);
    expect(await repo.readJobs(), isEmpty);
    reader.auto = (n, _) => _ok(n);
    await queue.enqueue('s', labs);
    await untilState(labs, ReadState.read);
  });

  test('a waiting page corrected to printed changes lane', () async {
    await add(icu, [7]);
    await add(labs, [5]);
    await queue.enqueue('s', icu);
    await untilReading({7});
    await queue.enqueue('s', labs);
    final p = (await repo.pages('s')).firstWhere((p) => p.id == 'p5');
    await repo.savePages([p.copyWith(writingChoice: () => Writing.printed)]);
    await queue.reroute('p5');
    await untilReading({7, 5});
    expect(reader.log.last, (5, ReadTier.fast));
    reader.answer(5, _ok(5));
    reader.answer(7, _ok(7));
    await untilState(icu, ReadState.read);
  });

  test('a waiting page moved away or deleted is left out', () async {
    await add(labs, [5, 6, 8]);
    await queue.enqueue('s', labs);
    await untilReading({5});
    final six = (await repo.pages('s')).firstWhere((p) => p.id == 'p6');
    await repo.savePages([six.copyWith(section: echo)]);
    await repo.deletePages(['p8']);
    reader.answer(5, _ok(5));
    await untilState(labs, ReadState.read);
    expect((await section(labs)).readPageIds, ['p5']);
    expect((await section(echo)).state, ReadState.notRead);
  });

  test('the file is deleted while a page is being read: nothing comes back', () async {
    await add(labs, [90]);
    await queue.enqueue('s', labs);
    await untilReading({90});
    await repo.deleteSession('s');
    reader.answer(90, _ok(90));
    await waitUntil(() => queue.isIdle, 'the queue to rest');
    expect(await repo.allSectionReads(), isEmpty);
    expect(await repo.readJobs(), isEmpty);
  });

  test('a page whose covers nobody has seen stays on the tablet; the others are read', () async {
    await add(labs, [90, 91]);
    final page = (await repo.pages('s')).last;
    await repo.savePages([page.copyWith(cover: () => const PageCover([], nameFound: true))]);
    reader.auto = (n, _) => _ok(n);
    await queue.enqueue('s', labs);
    await untilState(labs, ReadState.failed);
    expect((await section(labs)).failure, ReadFailure.cover);
    expect(reader.log, [(90, ReadTier.fast)]);
    // Seen and agreed with: only the page that was left is read.
    await repo.savePages([page.copyWith(cover: () => const PageCover([], checked: true))]);
    await queue.enqueue('s', labs);
    await untilState(labs, ReadState.read);
    expect(reader.log, [(90, ReadTier.fast), (91, ReadTier.fast)]);
  });
}
