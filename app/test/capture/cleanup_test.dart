import 'dart:io';

import 'package:cardioreg/capture/model/capture_page.dart';
import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/capture_session.dart';
import 'package:cardioreg/capture/model/capture_settings.dart';
import 'package:cardioreg/capture/model/cleanup_policy.dart';
import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/model/quality.dart';
import 'package:cardioreg/capture/store/capture_repository.dart';
import 'package:cardioreg/capture/store/cleanup.dart';
import 'package:cardioreg/capture/store/page_vault.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemKeys implements VaultKeyStore {
  List<int>? key;
  @override
  Future<List<int>?> read() async => key;
  @override
  Future<void> write(List<int> k) async => key = k;
}

final _now = DateTime.utc(2026, 12, 17, 12);

CaptureSession _session(String id, {required Duration age, SessionState state = SessionState.open}) => CaptureSession(
      id: id,
      caseId: 'case-$id',
      createdAt: _now.subtract(age),
      updatedAt: _now.subtract(age),
      state: state,
    );

CapturePage _page(String id, String session) => CapturePage(
      id: id,
      sessionId: session,
      section: CaptureSection.labs,
      position: 0,
      source: PageSource.scanner,
      look: Look.standard,
      quality: QualityReport.pending,
      state: PageState.added,
      createdAt: _now,
    );

void main() {
  group('policy', () {
    const settings = CaptureSettings.defaults; // 7 days, remind on

    test('deleted after 7 days, reminded in the last day, left alone before that', () {
      final plan = CleanupPolicy.plan([
        _session('old', age: const Duration(days: 7)),
        _session('soon', age: const Duration(days: 6, hours: 2)),
        _session('fresh', age: const Duration(days: 2)),
      ], settings, _now);
      expect([for (final s in plan.delete) s.id], ['old']);
      expect([for (final s in plan.remind) s.id], ['soon']);
    });

    test('reminded once only', () {
      final s = _session('soon', age: const Duration(days: 6, hours: 2)).copyWith(remindedAt: _now);
      expect(CleanupPolicy.plan([s], settings, _now).remind, isEmpty);
    });

    test('no reminder when the user turned it off', () {
      final s = _session('soon', age: const Duration(days: 6, hours: 2));
      expect(CleanupPolicy.plan([s], settings.copyWith(remindDayBefore: false), _now).remind, isEmpty);
    });

    test('finished sessions: photos go unless the user keeps them', () {
      final s = _session('done', age: const Duration(hours: 1), state: SessionState.done);
      expect(CleanupPolicy.plan([s], settings, _now).delete, hasLength(1));
      expect(CleanupPolicy.plan([s], settings.copyWith(keepPhotosAfterConfirming: true), _now).delete, isEmpty);
    });

    test('days left shown on the record', () {
      expect(CleanupPolicy.daysLeft(_session('a', age: const Duration(days: 1)), settings, _now), 6);
      expect(CleanupPolicy.daysLeft(_session('b', age: const Duration(days: 9)), settings, _now), 0);
    });
  });

  group('runner', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('cleanup_test'));
    tearDown(() async => dir.delete(recursive: true));

    test('deletes old sessions with their photos, keeps fresh ones, removes stray files', () async {
      final repo = MemoryCaptureRepository();
      final vault = await PageVault.open(dir, _MemKeys());
      await repo.saveSession(_session('old', age: const Duration(days: 8)));
      await repo.saveSession(_session('fresh', age: const Duration(days: 1)));
      final oldPage = _page('p-old', 'old'), freshPage = _page('p-fresh', 'fresh');
      await repo.savePages([oldPage, freshPage]);
      for (final p in [oldPage, freshPage]) {
        await vault.put(p.originalFile, [1, 2, 3]);
        await vault.put(p.lookFile, [4, 5, 6]);
      }
      await vault.put('stray-1.orig', [9]);

      final r = await Cleanup(repo, vault, clock: () => _now).run();

      expect(r.deletedSessions, 1);
      expect(r.deletedFiles, 3); // two photos of the old page + one stray file
      expect([for (final s in await repo.allSessions()) s.id], ['fresh']);
      expect(await vault.list(), {freshPage.originalFile, freshPage.lookFile});
    });

    test('marks reminded sessions so the note shows once', () async {
      final repo = MemoryCaptureRepository();
      final vault = await PageVault.open(dir, _MemKeys());
      await repo.saveSession(_session('soon', age: const Duration(days: 6, hours: 6)));
      final first = await Cleanup(repo, vault, clock: () => _now).run();
      final second = await Cleanup(repo, vault, clock: () => _now).run();
      expect(first.remind, hasLength(1));
      expect(second.remind, isEmpty);
    });
  });
}
