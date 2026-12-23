// Reads sections in the background, one at a time, ICU first. Lives as long as the app (not one screen), so
// reading goes on while the doctor works elsewhere. If the app is closed, waiting and interrupted sections are
// picked up again the next time the module opens.
//
// A section's result is only ever written here; the doctor's checks are written by the session controller.
// Every write reads the latest saved state first, so neither overwrites the other.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/page_ops.dart';
import '../model/section_read.dart';
import '../store/capture_repository.dart';
import '../store/page_vault.dart';
import 'result_merge.dart';
import 'section_reader.dart';

class ReadQueue extends ChangeNotifier {
  ReadQueue(this._repo, this._vault, this._reader, {DateTime Function()? clock, this.retryOffline = const Duration(seconds: 30)})
      : _now = clock ?? DateTime.now;

  final CaptureRepository _repo;
  final PageVault _vault;
  final SectionReader Function() _reader;
  final DateTime Function() _now;
  final Duration retryOffline;

  final Map<String, (int, int)> _progress = {};
  String? _current;
  bool _cancelCurrent = false;
  bool _running = false;

  /// True when nothing is being read, so tests can wait for the real end of the work.
  @visibleForTesting
  bool get isIdle => !_running;

  Timer? _retry;
  bool _disposed = false;

  /// Changes whenever a section's state or result is saved (not on page progress), so listeners reload only then.
  int revision = 0;

  static String _key(String sessionId, CaptureSection s) => '$sessionId|${s.id}';

  /// Pages done and total while a section is being read.
  (int, int)? progress(String sessionId, CaptureSection s) => _progress[_key(sessionId, s)];

  Future<SectionRead> _latest(String sessionId, CaptureSection s) async {
    for (final r in await _repo.sectionReads(sessionId)) {
      if (r.section == s) return r;
    }
    return SectionRead.initial(sessionId, s, _now().toUtc());
  }

  Future<void> _save(SectionRead r) async {
    await _repo.saveSectionRead(r.copyWith(updatedAt: _now().toUtc()));
    revision++;
    _notify();
  }

  /// After the app was closed: interrupted sections wait again, offline ones are retried.
  Future<void> resume() async {
    for (final r in await _repo.allSectionReads()) {
      if (r.state == ReadState.reading || (r.state == ReadState.failed && r.failure == ReadFailure.offline)) {
        await _save(r.copyWith(state: ReadState.waiting, clearFailure: true));
      }
    }
    unawaited(_pump());
  }

  /// Puts a section in the queue (Read, Retry, Read new pages).
  Future<void> enqueue(String sessionId, CaptureSection s) async {
    final r = await _latest(sessionId, s);
    if (r.state == ReadState.waiting || r.state == ReadState.reading) return;
    await _save(r.copyWith(state: ReadState.waiting, clearFailure: true));
    unawaited(_pump());
  }

  /// Takes a section out of the queue, or stops it while it is being read (nothing it read is kept).
  Future<void> cancel(String sessionId, CaptureSection s) async {
    if (_current == _key(sessionId, s)) {
      _cancelCurrent = true;
      return;
    }
    final r = await _latest(sessionId, s);
    if (r.state == ReadState.waiting) {
      await _save(r.copyWith(state: r.result == null ? ReadState.notRead : ReadState.read));
    }
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (!_disposed) {
        final waiting = (await _repo.allSectionReads()).where((r) => r.state == ReadState.waiting).toList()
          ..sort((a, b) {
            if (a.section.readFirst != b.section.readFirst) return a.section.readFirst ? -1 : 1;
            return a.updatedAt.compareTo(b.updatedAt);
          });
        if (waiting.isEmpty) break;
        await _readOne(waiting.first);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _readOne(SectionRead start) async {
    final key = _key(start.sessionId, start.section);
    _current = key;
    _cancelCurrent = false;
    try {
      await _save(start.copyWith(state: ReadState.reading));
      final all = PageOps.inSection(await _repo.pages(start.sessionId), start.section);
      // Once a section is read, only pages added after that are read; its values stay as they are.
      final toRead = start.result == null ? all : all.where((p) => !start.readPageIds.contains(p.id)).toList();
      if (toRead.isEmpty) {
        final r = await _latest(start.sessionId, start.section);
        await _save(r.copyWith(state: r.result == null ? ReadState.notRead : ReadState.read));
        return;
      }
      _progress[key] = (0, toRead.length);
      _notify();
      final inputs = <ReadPageInput>[];
      for (final (i, CapturePage p) in toRead.indexed) {
        final Uint8List? bytes = await _vault.get(p.lookFile) ?? await _vault.get(p.originalFile);
        if (bytes == null) continue;
        inputs.add(ReadPageInput(i + 1, bytes));
      }
      final outcome = await _reader().read(
        ReadRequest(section: start.section, pages: inputs),
        onPage: (done) {
          _progress[key] = (done, toRead.length);
          _notify();
        },
        cancelled: () => _cancelCurrent,
      );
      final latest = await _latest(start.sessionId, start.section);
      if (_cancelCurrent) {
        await _save(latest.copyWith(state: latest.result == null ? ReadState.notRead : ReadState.read));
        return;
      }
      switch (outcome) {
        case ReadDone(:final result):
          final ids = [for (final p in toRead) p.id];
          final merged = latest.result == null ? result : ResultMerge.addPages(latest.result!, result, latest.readPageIds.length);
          await _save(latest.copyWith(
            state: ReadState.read,
            result: merged,
            readPageIds: [...latest.readPageIds, ...ids],
            clearFailure: true,
          ));
        case ReadFailed(:final failure, :final message):
          await _save(latest.copyWith(
            state: latest.result != null && failure != ReadFailure.offline ? ReadState.read : ReadState.failed,
            failure: failure,
            failureText: message,
          ));
          if (failure == ReadFailure.offline) _scheduleRetry();
      }
    } catch (e, st) {
      debugPrint('Capture: reading stopped: $e\n$st');
      final latest = await _latest(start.sessionId, start.section);
      await _save(latest.copyWith(state: ReadState.failed, failure: ReadFailure.other, failureText: 'reading stopped'));
    } finally {
      _current = null;
      _progress.remove(key);
      _notify();
    }
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = Timer(retryOffline, () {
      if (!_disposed) unawaited(resume());
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    super.dispose();
  }
}
