// The capture module's own encrypted database (capture.db), separate from the patient records database.
//
// Why separate: a problem here (a failed upgrade, a damaged file) can never touch patient records, and the
// records database needs no upgrade for this module. Same encryption as the records database (SQLCipher),
// with its own key in Android secure storage. Not part of CardioReg backups.

import 'package:flutter/foundation.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import '../model/capture_page.dart';
import '../model/capture_session.dart';
import '../model/capture_settings.dart';
import '../model/read_job.dart';
import '../model/section_read.dart';
import 'capture_repository.dart';
import 'rows.dart';

class SqlCaptureRepository implements CaptureRepository {
  SqlCaptureRepository._(this._db);
  final Database _db;

  /// For tests: the same statements on a plain SQLite database.
  @visibleForTesting
  SqlCaptureRepository.on(this._db);

  static const schemaVersion = 4;

  static Future<SqlCaptureRepository> open({required String path, required String password}) async {
    final db = await openDatabase(
      path,
      password: password,
      version: schemaVersion,
      onConfigure: configure,
      onCreate: create,
      onUpgrade: upgrade,
    );
    return SqlCaptureRepository._(db);
  }

  @visibleForTesting
  static Future<void> configure(Database db) => db.execute('PRAGMA foreign_keys = ON');

  @visibleForTesting
  static Future<void> create(Database db, int version) async {
    final b = db.batch();
    for (final sql in createStatements) {
      b.execute(sql);
    }
    await b.commit(noResult: true);
  }

  @visibleForTesting
  static Future<void> upgrade(Database db, int from, int to) async {
    if (from < 2) await db.execute(sectionReadsTable);
    if (from < 3) {
      await db.execute('ALTER TABLE capture_pages ADD COLUMN printed_letters INTEGER');
      await db.execute('ALTER TABLE capture_pages ADD COLUMN writing TEXT');
      await db.execute(readJobsTable);
    }
    if (from < 4) {
      await db.execute('ALTER TABLE capture_pages ADD COLUMN cover TEXT');
      await db.execute("ALTER TABLE capture_sessions ADD COLUMN dates TEXT NOT NULL DEFAULT '{}'");
    }
    // Later versions add their steps here: if (from < 5) { ... }
  }

  /// Public so a test can check the statements are valid SQL.
  static const createStatements = [
    '''CREATE TABLE capture_sessions(
      id TEXT PRIMARY KEY,
      case_id TEXT NOT NULL,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      state TEXT NOT NULL,
      reminded_at TEXT,
      looks TEXT NOT NULL DEFAULT '{}',
      dates TEXT NOT NULL DEFAULT '{}')''',
    'CREATE INDEX capture_sessions_case ON capture_sessions(case_id, state)',
    '''CREATE TABLE capture_pages(
      id TEXT PRIMARY KEY,
      session_id TEXT NOT NULL REFERENCES capture_sessions(id) ON DELETE CASCADE,
      section TEXT NOT NULL,
      position INTEGER NOT NULL,
      source TEXT NOT NULL,
      look TEXT NOT NULL,
      quality TEXT NOT NULL DEFAULT '{}',
      state TEXT NOT NULL,
      hash TEXT,
      source_name TEXT,
      look_set INTEGER NOT NULL DEFAULT 0,
      turns INTEGER NOT NULL DEFAULT 0,
      printed_letters INTEGER,
      writing TEXT,
      cover TEXT,
      created_at TEXT NOT NULL)''',
    'CREATE INDEX capture_pages_session ON capture_pages(session_id, section, position)',
    '''CREATE TABLE capture_settings(
      id INTEGER PRIMARY KEY CHECK (id = 1),
      data TEXT NOT NULL)''',
    sectionReadsTable,
    readJobsTable,
  ];

  /// Version 2: reading state, the reader's result and the doctor's checks, per section.
  static const sectionReadsTable = '''CREATE TABLE capture_sections(
      session_id TEXT NOT NULL REFERENCES capture_sessions(id) ON DELETE CASCADE,
      section TEXT NOT NULL,
      state TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      failure TEXT,
      failure_text TEXT,
      result TEXT,
      edits TEXT NOT NULL DEFAULT '{}',
      confirmed TEXT NOT NULL DEFAULT '[]',
      page_ids TEXT NOT NULL DEFAULT '[]',
      PRIMARY KEY (session_id, section))''';

  /// Version 3: the reading queue, one row per page.
  static const readJobsTable = '''CREATE TABLE capture_jobs(
      page_id TEXT PRIMARY KEY,
      session_id TEXT NOT NULL REFERENCES capture_sessions(id) ON DELETE CASCADE,
      section TEXT NOT NULL,
      position INTEGER NOT NULL,
      queued_at TEXT NOT NULL,
      state TEXT NOT NULL,
      route TEXT,
      tier TEXT,
      second_try INTEGER NOT NULL DEFAULT 0,
      answer TEXT,
      doubts TEXT NOT NULL DEFAULT '[]',
      failure TEXT,
      failure_text TEXT)''';

  @override
  Future<CaptureSession?> openSessionFor(String caseId) async {
    final r = await _db.query('capture_sessions',
        where: 'case_id = ? AND state = ?', whereArgs: [caseId, SessionState.open.id], orderBy: 'updated_at DESC', limit: 1);
    return r.isEmpty ? null : Rows.sessionFrom(r.first);
  }

  @override
  Future<List<CaptureSession>> allSessions() async =>
      [for (final r in await _db.query('capture_sessions')) Rows.sessionFrom(r)];

  @override
  Future<void> saveSession(CaptureSession s) => _db.transaction((tx) async {
        // Never "insert or replace" here: SQLite replaces by deleting the old row, and that delete cascades to
        // every page and reading of the session.
        final row = Rows.session(s);
        final updated = await tx.update('capture_sessions', row, where: 'id = ?', whereArgs: [s.id]);
        if (updated == 0) await tx.insert('capture_sessions', row);
      });

  @override
  Future<void> deleteSession(String sessionId) => _db.transaction((tx) async {
        await tx.delete('capture_jobs', where: 'session_id = ?', whereArgs: [sessionId]);
        await tx.delete('capture_sections', where: 'session_id = ?', whereArgs: [sessionId]);
        await tx.delete('capture_pages', where: 'session_id = ?', whereArgs: [sessionId]);
        await tx.delete('capture_sessions', where: 'id = ?', whereArgs: [sessionId]);
      });

  @override
  Future<List<CapturePage>> pages(String sessionId) async => [
        for (final r in await _db.query('capture_pages',
            where: 'session_id = ?', whereArgs: [sessionId], orderBy: 'section, position'))
          Rows.pageFrom(r),
      ];

  @override
  Future<void> savePages(List<CapturePage> pages) =>
      _insertAll('capture_pages', [for (final p in pages) Rows.page(p)]);

  @override
  Future<void> deletePages(Iterable<String> pageIds) => _deleteAll('capture_pages', 'id', pageIds);

  @override
  Future<CaptureSettings> settings() async {
    final r = await _db.query('capture_settings', where: 'id = 1');
    if (r.isEmpty) return CaptureSettings.defaults;
    return CaptureSettings.fromJson(Rows.decodeMap(r.first['data']));
  }

  @override
  Future<void> saveSettings(CaptureSettings s) => _db.insert(
      'capture_settings', {'id': 1, 'data': Rows.encodeMap(s.toJson())},
      conflictAlgorithm: ConflictAlgorithm.replace);

  @override
  Future<List<SectionRead>> sectionReads(String sessionId) async => [
        for (final r in await _db.query('capture_sections', where: 'session_id = ?', whereArgs: [sessionId]))
          Rows.sectionReadFrom(r),
      ];

  @override
  Future<List<SectionRead>> allSectionReads() async =>
      [for (final r in await _db.query('capture_sections')) Rows.sectionReadFrom(r)];

  @override
  Future<void> saveSectionRead(SectionRead r) =>
      _db.insert('capture_sections', Rows.sectionRead(r), conflictAlgorithm: ConflictAlgorithm.replace);

  @override
  Future<List<ReadJob>> readJobs() async => [for (final r in await _db.query('capture_jobs')) Rows.jobFrom(r)];

  @override
  Future<void> saveReadJobs(List<ReadJob> jobs) => _insertAll('capture_jobs', [for (final j in jobs) Rows.job(j)]);

  @override
  Future<void> deleteReadJobs(Iterable<String> pageIds) => _deleteAll('capture_jobs', 'page_id', pageIds);

  /// Insert or replace, all or nothing. Only for tables no other table refers to (see [saveSession]).
  Future<void> _insertAll(String table, List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return;
    await _db.transaction((tx) async {
      final b = tx.batch();
      for (final row in rows) {
        b.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await b.commit(noResult: true);
    });
  }

  Future<void> _deleteAll(String table, String column, Iterable<String> ids) async {
    final all = ids.toList();
    if (all.isEmpty) return;
    await _db.transaction((tx) async {
      final b = tx.batch();
      for (final id in all) {
        b.delete(table, where: '$column = ?', whereArgs: [id]);
      }
      await b.commit(noResult: true);
    });
  }
}
