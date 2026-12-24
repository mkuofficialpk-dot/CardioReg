// The capture database's own SQL, run on a real SQLite (without encryption, which does not change the SQL).

import 'package:cardioreg/capture/model/capture_page.dart';
import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/capture_session.dart';
import 'package:cardioreg/capture/model/case_facts.dart';
import 'package:cardioreg/capture/model/look.dart';
import 'package:cardioreg/capture/model/page_cover.dart';
import 'package:cardioreg/capture/model/quality.dart';
import 'package:cardioreg/capture/model/read_job.dart';
import 'package:cardioreg/capture/model/section_read.dart';
import 'package:cardioreg/capture/model/writing.dart';
import 'package:cardioreg/capture/store/sql_capture_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  final now = DateTime.utc(2026, 12, 24);
  final session = CaptureSession(id: 's', caseId: 'c', createdAt: now, updatedAt: now);
  final page = CapturePage(
    id: 'p',
    sessionId: 's',
    section: CaptureSection.labs,
    position: 0,
    source: PageSource.scanner,
    look: Look.standard,
    quality: QualityReport.pending,
    state: PageState.added,
    createdAt: now,
    printedLetters: 412,
    writingChoice: Writing.handwritten,
  );
  final job = ReadJob(
    pageId: 'p',
    sessionId: 's',
    section: CaptureSection.labs,
    position: 0,
    queuedAt: now,
    route: 'printed',
    tier: ReadTier.strong,
    secondTry: true,
    answer: const PageAnswer({'cardioreg': {'hb': 12.8}}, doubts: ['many unsure values']),
  );

  late Database db;
  late SqlCaptureRepository repo;

  Future<Database> open({required int version, OnDatabaseCreateFn? onCreate}) => databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
            version: version, onConfigure: SqlCaptureRepository.configure, onCreate: onCreate, singleInstance: false),
      );

  Future<void> fill() async {
    await repo.saveSession(session);
    await repo.savePages([page]);
    await repo.saveSectionRead(SectionRead.initial('s', CaptureSection.labs, now));
    await repo.saveReadJobs([job]);
  }

  setUp(() async {
    db = await open(version: SqlCaptureRepository.schemaVersion, onCreate: SqlCaptureRepository.create);
    repo = SqlCaptureRepository.on(db);
  });
  tearDown(() => db.close());

  test('saving a session again keeps its pages, readings and queue', () async {
    await fill();
    await repo.saveSession(session.copyWith(updatedAt: now.add(const Duration(minutes: 1))));
    expect((await repo.openSessionFor('c'))!.updatedAt, now.add(const Duration(minutes: 1)));
    expect(await repo.pages('s'), hasLength(1));
    expect(await repo.sectionReads('s'), hasLength(1));
    expect(await repo.readJobs(), hasLength(1));
  });

  test('a page and its job come back as saved', () async {
    await fill();
    expect((await repo.pages('s')).single, page);
    final j = (await repo.readJobs()).single;
    expect((j.route, j.tier, j.secondTry, j.state, j.queuedAt), ('printed', ReadTier.strong, true, JobState.waiting, now));
    expect(j.answer!.result, {'cardioreg': {'hb': 12.8}});
    expect(j.answer!.doubts, ['many unsure values']);
    await repo.deleteReadJobs(['p']);
    expect(await repo.readJobs(), isEmpty);
  });

  test('deleting a session leaves nothing behind', () async {
    await fill();
    await repo.deleteSession('s');
    for (final table in ['capture_sessions', 'capture_pages', 'capture_sections', 'capture_jobs']) {
      expect(await db.query(table), isEmpty, reason: table);
    }
  });

  test('upgrading from version 2 keeps the pages already there', () async {
    await db.close();
    db = await open(
        version: 2,
        onCreate: (db, _) async {
          for (final sql in SqlCaptureRepository.createStatements) {
            if (sql == SqlCaptureRepository.readJobsTable) continue;
            await db.execute(sql.replaceAll('      printed_letters INTEGER,\n      writing TEXT,\n      cover TEXT,\n', '').replaceAll(",\n      dates TEXT NOT NULL DEFAULT '{}'", ''));
          }
        });
    await db.insert('capture_sessions',
        {'id': 's', 'case_id': 'c', 'created_at': '$now', 'updated_at': '$now', 'state': SessionState.open.id});
    await db.insert('capture_pages', {
      'id': 'p', 'session_id': 's', 'section': 'labs', 'position': 0, 'source': 'scanner', 'look': 'enhanced',
      'state': 'added', 'created_at': '$now', //
    });
    await SqlCaptureRepository.upgrade(db, 2, SqlCaptureRepository.schemaVersion);
    repo = SqlCaptureRepository.on(db);
    final p = (await repo.pages('s')).single;
    expect((p.printedLetters, p.writingChoice), (null, null));
    await repo.savePages([p.copyWith(printedLetters: () => 5, cover: () => const PageCover([CoverBox(1, 2, 3, 4)], checked: true))]);
    await repo.saveReadJobs([job]);
    expect((await repo.pages('s')).single.printedLetters, 5);
    expect((await repo.pages('s')).single.cover!.boxes, const [CoverBox(1, 2, 3, 4)]);
    final session = (await repo.allSessions()).single;
    await repo.saveSession(session.copyWith(dates: const CaseDates(surgery: '2026-12-05')));
    expect((await repo.allSessions()).single.dates.surgery, '2026-12-05');
    expect(await repo.pages('s'), hasLength(1), reason: 'saving a session never touches its pages');
  });
}
