// What the capture module needs from storage, as one interface.
//
// Production: SqlCaptureRepository (its own encrypted database file, separate from patient records).
// Tests, and the fallback if that database cannot open: MemoryCaptureRepository.
// Screens and the reading queue only ever see this interface, so the storage can change without touching them.

import '../model/capture_page.dart';
import '../model/capture_session.dart';
import '../model/capture_settings.dart';
import '../model/read_job.dart';
import '../model/section_read.dart';

abstract interface class CaptureRepository {
  /// The open session for a record, if any.
  Future<CaptureSession?> openSessionFor(String caseId);

  Future<List<CaptureSession>> allSessions();

  Future<void> saveSession(CaptureSession s);

  /// Deletes the session and its page rows (photos are deleted by the caller through the vault).
  Future<void> deleteSession(String sessionId);

  Future<List<CapturePage>> pages(String sessionId);

  /// Saves pages in one transaction (insert or replace).
  Future<void> savePages(List<CapturePage> pages);

  Future<void> deletePages(Iterable<String> pageIds);

  Future<CaptureSettings> settings();

  Future<void> saveSettings(CaptureSettings s);

  /// Reading state and results of every section of a session (sections never read have no entry).
  Future<List<SectionRead>> sectionReads(String sessionId);

  /// Across all sessions (the reading queue resumes from here).
  Future<List<SectionRead>> allSectionReads();

  Future<void> saveSectionRead(SectionRead r);

  /// Pages in the reading queue, across all sessions.
  Future<List<ReadJob>> readJobs();

  /// Saves jobs in one transaction (insert or replace).
  Future<void> saveReadJobs(List<ReadJob> jobs);

  Future<void> deleteReadJobs(Iterable<String> pageIds);
}

/// Keeps everything in memory. Used by tests, and as a fallback so the module still opens (without keeping pages
/// after the app closes) if the database cannot be opened.
class MemoryCaptureRepository implements CaptureRepository {
  final _sessions = <String, CaptureSession>{};
  final _pages = <String, CapturePage>{};
  final _reads = <String, SectionRead>{};
  final _jobs = <String, ReadJob>{};
  CaptureSettings _settings = CaptureSettings.defaults;

  @override
  Future<CaptureSession?> openSessionFor(String caseId) async {
    for (final s in _sessions.values) {
      if (s.caseId == caseId && s.state == SessionState.open) return s;
    }
    return null;
  }

  @override
  Future<List<CaptureSession>> allSessions() async => _sessions.values.toList();

  @override
  Future<void> saveSession(CaptureSession s) async => _sessions[s.id] = s;

  @override
  Future<void> deleteSession(String sessionId) async {
    _sessions.remove(sessionId);
    _pages.removeWhere((_, p) => p.sessionId == sessionId);
    _reads.removeWhere((_, r) => r.sessionId == sessionId);
    _jobs.removeWhere((_, j) => j.sessionId == sessionId);
  }

  @override
  Future<List<CapturePage>> pages(String sessionId) async =>
      _pages.values.where((p) => p.sessionId == sessionId).toList();

  @override
  Future<void> savePages(List<CapturePage> pages) async {
    for (final p in pages) {
      _pages[p.id] = p;
    }
  }

  @override
  Future<void> deletePages(Iterable<String> pageIds) async {
    for (final id in pageIds) {
      _pages.remove(id);
    }
  }

  @override
  Future<CaptureSettings> settings() async => _settings;

  @override
  Future<void> saveSettings(CaptureSettings s) async => _settings = s;

  @override
  Future<List<SectionRead>> sectionReads(String sessionId) async =>
      _reads.values.where((r) => r.sessionId == sessionId).toList();

  @override
  Future<List<SectionRead>> allSectionReads() async => _reads.values.toList();

  @override
  Future<void> saveSectionRead(SectionRead r) async => _reads['${r.sessionId}|${r.section.id}'] = r;

  @override
  Future<List<ReadJob>> readJobs() async => _jobs.values.toList();

  @override
  Future<void> saveReadJobs(List<ReadJob> jobs) async {
    for (final j in jobs) {
      _jobs[j.pageId] = j;
    }
  }

  @override
  Future<void> deleteReadJobs(Iterable<String> pageIds) async => pageIds.toList().forEach(_jobs.remove);
}
