// Reads pages in the background. Lives as long as the app (not one screen), so reading goes on while the doctor
// works elsewhere. The queue is saved: after the app closes, it carries on where it was, and pages already read
// are not read again.
//
// Every page is its own job in one of two lanes that run side by side (which lane: RoutePolicy; which page next:
// ReadOrder). A model that is busy rests its own lane only. When all pages of a section are finished, their
// answers become the section's result.
//
// Every change to the saved state goes through [_locked], one at a time, so the lanes never overwrite each other.
// Requests to the reader run outside it.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/case_facts.dart';
import '../model/page_ops.dart';
import '../model/read_job.dart';
import '../model/section_read.dart';
import '../processing/text_finder.dart';
import '../store/capture_repository.dart';
import '../store/page_vault.dart';
import 'covered_page.dart';
import 'page_reader.dart';
import 'read_order.dart';
import 'result_merge.dart';
import 'route_policy.dart';
import 'section_assembler.dart';

class ReadQueue extends ChangeNotifier {
  ReadQueue(
    this._repo,
    this._vault,
    this._reader, {
    RoutePolicy? policy,
    SectionAssembler assembler = const DatedAssembler(),
    TextFinder? finder,
    CoverPainter painter = const JpegCoverPainter(),
    DateTime Function()? clock,
    this.retryOffline = const Duration(seconds: 30),
    this.busyWaits = const [Duration(seconds: 30), Duration(minutes: 1), Duration(minutes: 2)],
  })  : policy = policy ?? RoutePolicy.builtIn,
        _assembler = assembler,
        _finder = finder,
        _painter = painter,
        _now = clock ?? DateTime.now;

  final CaptureRepository _repo;
  final PageVault _vault;
  final PageReader Function() _reader;
  final RoutePolicy policy;
  final SectionAssembler _assembler;
  final TextFinder? _finder;
  final CoverPainter _painter;
  final DateTime Function() _now;
  final Duration retryOffline;

  /// Rests after each "busy" answer in a row. One more busy answer after the last rest and the lane gives up:
  /// its sections say so and offer Retry.
  final List<Duration> busyWaits;

  late final _router = _Worker(_routeNext);
  late final Map<ReadLane, _Lane> _lanes = {for (final l in ReadLane.values) l: _Lane(_Worker(() => _readNext(l)))};

  /// Pages being read right now.
  final Map<String, _Ticket> _tickets = {};
  final Map<String, (int, int)> _progress = {};
  bool _offline = false;
  Timer? _offlineTimer;
  bool _disposed = false;

  /// Changes whenever a section's state or result is saved (not on page progress), so listeners reload only then.
  int revision = 0;

  /// True when nothing is being read, so tests can wait for the real end of the work.
  @visibleForTesting
  bool get isIdle => !_router.running && _lanes.values.every((l) => !l.worker.running);

  static String _key(String sessionId, CaptureSection s) => '$sessionId|${s.id}';

  Future<bool> get readerSetUp => _reader().isSetUp;

  /// Pages finished and total while a section is being read.
  (int, int)? progress(String sessionId, CaptureSection s) => _progress[_key(sessionId, s)];

  // ------------------------------------------------------------------ asked by the screens

  /// Puts a section's unread pages in the queue (Read, Retry, Read new pages). Pages an earlier try already read
  /// keep their answer, unless [fresh].
  Future<void> enqueue(String sessionId, CaptureSection s, {bool fresh = false}) async {
    await _locked(() async {
      final r = await _latest(sessionId, s);
      if (r.state == ReadState.waiting || r.state == ReadState.reading) return;
      if (fresh) await _repo.deleteReadJobs([for (final j in await _jobsOf(sessionId, s)) j.pageId]);
      await _queueUnread(r);
      await _settle(sessionId, s);
    });
    _kick();
  }

  /// Takes a section out of the queue, or stops it while it is being read (nothing it read is kept).
  Future<void> cancel(String sessionId, CaptureSection s) => _locked(() async {
        final jobs = await _jobsOf(sessionId, s);
        for (final j in jobs) {
          _tickets.remove(j.pageId)?.cancelled = true;
        }
        await _repo.deleteReadJobs([for (final j in jobs) j.pageId]);
        await _settle(sessionId, s);
      });

  /// The user corrected how a page is written: if it is still waiting for its first read, its lane is chosen again.
  Future<void> reroute(String pageId) async {
    await _locked(() async {
      final j = await _job(pageId);
      if (j == null || j.state != JobState.waiting || j.secondTry) return;
      final page = await _pageOf(j);
      if (page != null) await _repo.saveReadJobs([_routed(j, page)]);
    });
    _kick();
  }

  /// After the app was closed, or internet may be back: unfinished sections carry on.
  Future<void> resume() async {
    await _locked(() async {
      _offline = false;
      final interrupted = [
        for (final j in await _repo.readJobs())
          if (j.state == JobState.reading && !_tickets.containsKey(j.pageId)) j.copyWith(state: JobState.waiting),
      ];
      await _repo.saveReadJobs(interrupted);
      for (final r in await _repo.allSectionReads()) {
        final unfinished = r.state == ReadState.waiting ||
            r.state == ReadState.reading ||
            (r.state == ReadState.failed && r.failure == ReadFailure.offline);
        if (!unfinished) continue;
        await _queueUnread(r);
        await _settle(r.sessionId, r.section);
      }
    });
    _kick();
  }

  // ------------------------------------------------------------------ the queue

  void _kick() {
    _router.kick();
    for (final l in _lanes.values) {
      l.worker.kick();
    }
  }

  /// Makes sure every unread page of a section has a job that can run.
  Future<void> _queueUnread(SectionRead r) async {
    final jobs = {for (final j in await _jobsOf(r.sessionId, r.section)) j.pageId: j};
    final now = _now().toUtc();
    await _repo.saveReadJobs([
      for (final p in await _unread(r))
        if (jobs[p.id] == null || jobs[p.id]!.state == JobState.failed)
          _routed(ReadJob(pageId: p.id, sessionId: r.sessionId, section: r.section, position: p.position, queuedAt: now), p),
    ]);
  }

  bool _needsMeasuring(CapturePage p) =>
      _finder != null && p.printedLetters == null && p.writingChoice == null && !policy.isFixed(p.section);

  /// The job with its route, or without one if the page has to be measured first ([_routeNext]).
  ReadJob _routed(ReadJob j, CapturePage p) {
    if (_needsMeasuring(p)) return j.routed(null, null);
    final route = policy.routeFor(p);
    return j.routed(route.name, route.tier);
  }

  /// Measures one page that has no route yet and sends it to a lane. False when there is none.
  Future<bool> _routeNext() async {
    if (_disposed) return false;
    final next = (await _repo.readJobs()).where((j) => j.state == JobState.waiting && !j.isRouted).toList()
      ..sort((a, b) => a.queuedAt.compareTo(b.queuedAt));
    if (next.isEmpty) return false;
    final job = next.first;
    final page = await _pageOf(job);
    int? letters;
    if (page != null && _needsMeasuring(page)) {
      final bytes = await _bytes(page);
      if (bytes != null) letters = (await _finder?.words(bytes))?.letters;
    }
    await _locked(() async {
      final current = await _job(job.pageId);
      if (current == null || current.isRouted || current.state != JobState.waiting) return;
      final now = await _pageOf(current); // read again: the user may have just corrected or moved it
      if (now == null) return _drop(current);
      final route = policy.routeFor(now, letters: letters);
      await _repo.saveReadJobs([current.routed(route.name, route.tier)]);
    });
    for (final l in _lanes.values) {
      l.worker.kick();
    }
    return true;
  }

  /// Reads the lane's next page. False when there is nothing to do now.
  Future<bool> _readNext(ReadLane laneId) async {
    final lane = _lanes[laneId]!;
    if (_disposed || _offline || lane.resting) return false;
    final ticket = _Ticket();
    ReadJob? job;
    CapturePage? page;
    await _locked(() async {
      job = ReadOrder.next(await _repo.readJobs(), laneId);
      if (job == null) return;
      page = await _pageOf(job!);
      if (page == null) return _drop(job!);
      _tickets[job!.pageId] = ticket;
      await _repo.saveReadJobs([job!.copyWith(state: JobState.reading)]);
      await _settle(job!.sessionId, job!.section);
    });
    if (job == null) return false;
    if (page == null) return true;

    final outcome = await _read(job!, page!, ticket);
    await _locked(() async {
      if (ticket.cancelled) return;
      _tickets.remove(job!.pageId);
      final current = await _job(job!.pageId);
      if (current == null) return; // the session was deleted meanwhile
      await _apply(lane, current, outcome);
    });
    return true;
  }

  Future<PageOutcome> _read(ReadJob job, CapturePage page, _Ticket ticket) async {
    try {
      final bytes = await _bytes(page);
      if (bytes == null) return const PageFailed(ReadFailure.other, 'a photo could not be opened');
      final reader = _reader();
      if (!await reader.isSetUp) return PageFailed.notSetUp;
      final settings = await _repo.settings();
      final covered = await CoveredPage.make(bytes, page.cover, alone: !settings.checkCovers, painter: _painter);
      if (covered == null) return const PageFailed(ReadFailure.cover, 'check what is covered first');
      final route = policy.route(job.route) ?? policy.routeFor(page);
      return await reader.read(
        PageRequest(section: job.section, page: covered, route: route, tier: job.tier!, dates: await _datesOf(job.sessionId)),
        cancelled: () => ticket.cancelled || _disposed,
      );
    } catch (e, st) {
      debugPrint('Capture: reading stopped: $e\n$st');
      return const PageFailed(ReadFailure.other, 'reading stopped');
    }
  }

  Future<void> _apply(_Lane lane, ReadJob job, PageOutcome outcome) async {
    switch (outcome) {
      case PageRead(:final answer):
        lane.busyInARow = 0;
        final again = policy.route(job.route)?.escalateTo;
        if (answer.doubts.isNotEmpty && !job.secondTry && again != null) {
          await _repo.saveReadJobs([job.copyWith(state: JobState.waiting, tier: again, secondTry: true, answer: answer)]);
          _lanes[again.lane]!.worker.kick();
        } else {
          final first = job.answer;
          final better = first != null && first.doubts.length < answer.doubts.length ? first : answer;
          await _repo.saveReadJobs([job.copyWith(state: JobState.done, answer: better)]);
        }
      case PageFailed(failure: ReadFailure.offline):
        await _repo.saveReadJobs([job.copyWith(state: JobState.waiting)]);
        _waitForInternet();
      case PageFailed(failure: ReadFailure.busy, :final message, :final retryAfter):
        await _repo.saveReadJobs([job.copyWith(state: JobState.waiting)]);
        if (lane.busyInARow < busyWaits.length) {
          lane.rest(retryAfter ?? busyWaits[lane.busyInARow]);
        } else {
          lane.busyInARow = 0;
          await _giveUp(await _waitingIn(job.tier!.lane), ReadFailure.busy, message);
          return;
        }
      case PageFailed(failure: ReadFailure.notSetUp, :final message):
        final rest = await _jobsOf(job.sessionId, job.section);
        await _giveUp([for (final j in rest) if (j.state == JobState.waiting || j.pageId == job.pageId) j], ReadFailure.notSetUp, message);
        return;
      case PageFailed(:final failure, :final message):
        await _giveUp([job], failure, message);
        return;
    }
    await _settle(job.sessionId, job.section);
  }

  /// These pages will not be read now. One that already has a first answer keeps it.
  Future<void> _giveUp(List<ReadJob> jobs, ReadFailure failure, String message) async {
    await _repo.saveReadJobs([
      for (final j in jobs) j.answer != null ? j.copyWith(state: JobState.done) : j.failedWith(failure, message),
    ]);
    for (final (sessionId, section) in {for (final j in jobs) (j.sessionId, j.section)}) {
      await _settle(sessionId, section);
    }
  }

  void _waitForInternet() {
    _offline = true;
    _offlineTimer?.cancel();
    _offlineTimer = Timer(retryOffline, () {
      if (!_disposed) unawaited(resume());
    });
  }

  /// The page is gone or was moved to another section: it is no longer part of this reading.
  Future<void> _drop(ReadJob j) async {
    await _repo.deleteReadJobs([j.pageId]);
    await _settle(j.sessionId, j.section);
  }

  // ------------------------------------------------------------------ a section's state

  /// Works out where a section is from its jobs, and saves it. The only place a section's reading state changes.
  Future<void> _settle(String sessionId, CaptureSection s) async {
    final jobs = await _jobsOf(sessionId, s);
    final r = await _latest(sessionId, s);
    final before = r.result == null ? ReadState.notRead : ReadState.read;
    if (jobs.isEmpty) return _finish(r, r.copyWith(state: before, clearFailure: true));

    final finished = jobs.where((j) => j.state.isFinished).length;
    if (finished < jobs.length) {
      _progress[_key(sessionId, s)] = (finished, jobs.length);
      final reading = jobs.any((j) => j.state == JobState.reading);
      final next = reading || (finished > 0 && !_offline)
          ? r.copyWith(state: ReadState.reading, clearFailure: true)
          : _offline
              ? r.copyWith(state: ReadState.failed, failure: ReadFailure.offline, failureText: 'no internet')
              : r.copyWith(state: ReadState.waiting, clearFailure: true);
      return _save(r, next);
    }

    // A page the reader could not read is reported on its own. Anything else (busy, not set up) can be retried, so
    // the section is not called read; the pages that were read keep their answers for the retry.
    final failed = jobs.where((j) => j.state == JobState.failed).toList();
    final stopped = failed.where((j) => j.failure != ReadFailure.other).firstOrNull ??
        (failed.length == jobs.length ? failed.first : null);
    if (stopped != null) {
      return _finish(
          r,
          r.copyWith(
              state: r.result == null ? ReadState.failed : ReadState.read,
              failure: stopped.failure,
              failureText: stopped.failureText));
    }

    final byPage = {for (final j in jobs) j.pageId: j};
    final pages = [for (final p in await _unread(r)) if (byPage.containsKey(p.id)) p];
    if (pages.isEmpty) {
      await _repo.deleteReadJobs(byPage.keys);
      return _finish(r, r.copyWith(state: before, clearFailure: true));
    }
    final result = _assembler.assemble(s, [
      for (final p in pages) byPage[p.id]!.state == JobState.done ? byPage[p.id]!.answer : null,
    ], await _datesOf(sessionId));
    await _finish(
        r,
        r.copyWith(
          state: ReadState.read,
          result: r.result == null ? result : ResultMerge.addPages(r.result!, result, r.readPageIds.length),
          readPageIds: [...r.readPageIds, for (final p in pages) p.id],
          clearFailure: true,
        ));
    // After the result is saved, so a crash in between loses nothing.
    await _repo.deleteReadJobs(byPage.keys);
  }

  Future<void> _finish(SectionRead from, SectionRead to) {
    _progress.remove(_key(to.sessionId, to.section));
    return _save(from, to);
  }

  Future<void> _save(SectionRead from, SectionRead to) async {
    final same = from.state == to.state && from.failure == to.failure && identical(from.result, to.result);
    if (!same) {
      await _repo.saveSectionRead(to.copyWith(updatedAt: _now().toUtc()));
      revision++;
    }
    _notify();
  }

  // ------------------------------------------------------------------ helpers

  Future<void> _lock = Future.value();

  /// Runs [action] after every earlier one has finished. Never call it from inside another.
  Future<void> _locked(Future<void> Function() action) {
    final run = _lock.then((_) => action());
    _lock = run.catchError((Object _) {});
    return run;
  }

  Future<SectionRead> _latest(String sessionId, CaptureSection s) async {
    for (final r in await _repo.sectionReads(sessionId)) {
      if (r.section == s) return r;
    }
    return SectionRead.initial(sessionId, s, _now().toUtc());
  }

  Future<List<ReadJob>> _jobsOf(String sessionId, CaptureSection s) async =>
      [for (final j in await _repo.readJobs()) if (j.sessionId == sessionId && j.section == s) j];

  Future<List<ReadJob>> _waitingIn(ReadLane lane) async =>
      [for (final j in await _repo.readJobs()) if (j.state == JobState.waiting && j.tier?.lane == lane) j];

  Future<ReadJob?> _job(String pageId) async =>
      (await _repo.readJobs()).where((j) => j.pageId == pageId).firstOrNull;

  /// The job's page, if it is still in the section it was queued for.
  Future<CapturePage?> _pageOf(ReadJob j) async =>
      (await _repo.pages(j.sessionId)).where((p) => p.id == j.pageId && p.section == j.section).firstOrNull;

  /// Once a section is read, only pages added after that are read; its values stay as they are.
  Future<List<CapturePage>> _unread(SectionRead r) async => [
        for (final p in PageOps.inSection(await _repo.pages(r.sessionId), r.section))
          if (!r.readPageIds.contains(p.id)) p,
      ];

  Future<CaseDates> _datesOf(String sessionId) async =>
      (await _repo.allSessions()).where((s) => s.id == sessionId).firstOrNull?.dates ?? CaseDates.none;

  Future<Uint8List?> _bytes(CapturePage p) async => await _vault.get(p.lookFile) ?? await _vault.get(p.originalFile);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _offlineTimer?.cancel();
    for (final l in _lanes.values) {
      l.timer?.cancel();
    }
    super.dispose();
  }
}

/// Whether a page's reading is still wanted when its answer comes back.
class _Ticket {
  bool cancelled = false;
}

class _Lane {
  _Lane(this.worker);
  final _Worker worker;
  int busyInARow = 0;
  Timer? timer;

  bool get resting => timer?.isActive ?? false;

  void rest(Duration wait) {
    busyInARow++;
    timer = Timer(wait, worker.kick);
  }
}

/// Runs [_step] again and again until it returns false. [kick] starts it, or makes a running one look once more,
/// so work added at the last moment is never missed.
class _Worker {
  _Worker(this._step);
  final Future<bool> Function() _step;
  bool running = false;
  bool _again = false;

  void kick() {
    _again = true;
    if (!running) unawaited(_run());
  }

  Future<void> _run() async {
    running = true;
    try {
      while (_again) {
        _again = false;
        while (await _step()) {}
      }
    } catch (e, st) {
      debugPrint('Capture: the reading queue stopped: $e\n$st'); // storage failed; the next kick tries again
    } finally {
      running = false;
    }
  }
}
