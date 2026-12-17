// Runs the cleanup policy: deletes old unread pages and finds sessions to remind about.
//
// Safe to run at any time and more than once. Each session is handled on its own: one failure is skipped and
// tried again next time, never stopping the rest.

import '../model/capture_page.dart';
import '../model/capture_session.dart';
import '../model/cleanup_policy.dart';
import 'capture_repository.dart';
import 'page_vault.dart';

class CleanupResult {
  const CleanupResult({this.deletedSessions = 0, this.deletedFiles = 0, this.remind = const [], this.failures = 0});
  final int deletedSessions, deletedFiles, failures;

  /// Sessions to show the "unread pages will be deleted tomorrow" note for.
  final List<CaptureSession> remind;
}

class Cleanup {
  Cleanup(this._repo, this._vault, {DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final CaptureRepository _repo;
  final PageVault _vault;
  final DateTime Function() _now;

  Future<CleanupResult> run() async {
    final now = _now().toUtc();
    final settings = await _repo.settings();
    final sessions = await _repo.allSessions();
    final plan = CleanupPolicy.plan(sessions, settings, now);
    var deletedSessions = 0, deletedFiles = 0, failures = 0;

    for (final s in plan.delete) {
      try {
        final pages = await _repo.pages(s.id);
        final files = [for (final p in pages) ...[p.originalFile, p.lookFile]];
        await _vault.delete(files);
        await _repo.deleteSession(s.id);
        deletedSessions++;
        deletedFiles += files.length;
      } catch (_) {
        failures++;
      }
    }

    final reminded = <CaptureSession>[];
    for (final s in plan.remind) {
      try {
        final marked = s.copyWith(remindedAt: now);
        await _repo.saveSession(marked);
        reminded.add(marked);
      } catch (_) {
        failures++;
      }
    }

    deletedFiles += await _removeOrphans();
    return CleanupResult(
        deletedSessions: deletedSessions, deletedFiles: deletedFiles, remind: reminded, failures: failures);
  }

  /// Deletes vault files that no page points to (for example after a crash between two steps).
  Future<int> _removeOrphans() async {
    try {
      final onDisk = await _vault.list();
      if (onDisk.isEmpty) return 0;
      final known = <String>{};
      for (final s in await _repo.allSessions()) {
        for (final CapturePage p in await _repo.pages(s.id)) {
          known
            ..add(p.originalFile)
            ..add(p.lookFile);
        }
      }
      final orphans = onDisk.difference(known);
      await _vault.delete(orphans);
      return orphans.length;
    } catch (_) {
      return 0;
    }
  }
}
