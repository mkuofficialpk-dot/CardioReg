// What must stay true about saved patient data, whatever is rebuilt around it. Runs the app's own SQL on a real
// SQLite (without encryption, which does not change the SQL). If one of these fails, saved records are at risk.

import 'dart:convert';
import 'dart:io';

import 'package:cardioreg/data/backup_codec.dart';
import 'package:cardioreg/data/store.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/fields.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'records.dart';

void main() {
  late Database db;
  late Store store;

  setUpAll(loadFields);
  setUp(() async {
    db = await openPlain();
    store = Store.on(db);
  });
  tearDown(() => db.close());

  Future<List<String>> auditActions() async => [for (final a in await store.auditLog()) a['action'] as String];

  group('a record', () {
    test('comes back exactly as it was saved, with its scores', () async {
      final c = await store.create(cabg(), registrar);
      c.data['grafts'] = [{'conduit': 'LIMA', 'target': 'LAD'}];
      c.data['_icu'] = {'arrival': '2026-10-01T14:00'};
      c.unverified.addAll(['phone', 'age']);
      await store.save(c, boss, changed: ['grafts']);

      final back = (await store.cases()).single;
      expect(jsonEncode(back.data), jsonEncode(c.data));
      expect(back.data['bmi'], isNotNull);
      expect(back.unverified, {'phone', 'age'});
      expect([back.createdBy, back.updatedBy], [registrar.name, boss.name]);
      expect((await db.query('cases')).single['mrn'], 'TEST-0001');
    });
    test('every change is in the audit log', () async {
      final c = await store.create(cabg(), boss);
      await store.save(c, clerk, changed: ['age', 'sex']);
      await store.save(c, clerk);
      await store.delete(c, boss);
      await store.restore(c, boss);
      await store.delete(c, boss);
      await store.deleteForever(c, boss);
      expect(await auditActions(), ['deleted forever', 'delete', 'restore', 'delete', 'edit', 'create']);
      expect((await store.auditLog())[4]['detail'], 'age, sex');
      expect((await store.auditLog())[4]['person'], clerk.name);
    });
    test('deleted ones leave the list, wait in the bin and can come back', () async {
      final c = await store.create(cabg(), boss);
      await store.delete(c, boss);
      expect([(await store.cases()).length, (await store.deletedCases()).length, await store.caseCount()], [0, 1, 0]);
      expect(await store.byMrn('TEST-0001'), isEmpty);
      await store.restore(c, boss);
      expect([(await store.cases()).length, (await store.deletedCases()).length, await store.caseCount()], [1, 0, 1]);
    });
    test('only something in the bin can be deleted forever', () async {
      final c = await store.create(cabg(), boss);
      await store.deleteForever(c, boss);
      expect(await store.cases(), hasLength(1));
    });
    test('is found by its MR number, however it is typed', () async {
      await store.create(cabg(mrn: 'mr-7 '), boss);
      expect(await store.byMrn(' MR-7'), hasLength(1));
      expect(await store.byMrn(''), isEmpty);
    });
    test('newest operation first', () async {
      await store.create(cabg(mrn: 'A', surgery: '2025-01-01'), boss);
      await store.create(cabg(mrn: 'B', surgery: '2026-01-01'), boss);
      expect([for (final c in await store.cases()) c.mrn], ['B', 'A']);
    });
    test('its status', () async {
      final c = await store.create({'mrn': 'X'}, boss);
      expect(c.status, CaseStatus.draft);
      c.data['surgery_date'] = '2099-01-01';
      expect(c.status, CaseStatus.inProgress);
      c.data['discharge_status'] = 'Alive';
      expect(c.status, CaseStatus.complete);
      c.data['surgery_date'] = '2020-01-01';
      expect(c.status, CaseStatus.followup);
      c.unverified.add('age');
      expect(c.status, CaseStatus.check);
    });
  });

  group('the team', () {
    test('a PIN works only for its person, and is never stored readable', () async {
      final a = await store.addPerson(' Dr. A ', Roles.consultant, '123456', null);
      final b = await store.addPerson('Dr. B', Roles.registrar, '654321', a);
      expect(a.name, 'Dr. A');
      expect(await store.checkPin(a, '123456'), isTrue);
      expect(await store.checkPin(a, '654321'), isFalse);
      expect(await store.checkPin(b, '654321'), isTrue);
      expect(jsonEncode(await db.query('people')), isNot(contains('123456')));
    });
    test('a removed person is off the list', () async {
      final a = await store.addPerson('Dr. A', Roles.consultant, '123456', null);
      final b = await store.addPerson('Dr. B', Roles.registrar, '654321', a);
      await store.removePerson(b, a);
      expect([for (final p in await store.people()) p.name], ['Dr. A']);
    });
    test('the saved role names never change: they are stored with each person', () {
      expect(Roles.all, ['Consultant · full access', 'Registrar · own cases', 'Data entry only']);
    });
    test('who may see and do what', () async {
      final byBoss = await store.create(cabg(), boss);
      final byRegistrar = await store.create(cabg(), registrar);
      final operated = await store.create(cabg(surgeon: registrar.name), boss);
      final assisted = await store.create({...cabg(), 'assistant': registrar.name}, boss);
      final all = [byBoss, byRegistrar, operated, assisted];
      expect(all.map(registrar.canSee), [false, true, true, true]);
      expect(all.map(otherRegistrar.canSee), everyElement(isFalse));
      expect([...all.map(boss.canSee), ...all.map(clerk.canSee)], everyElement(isTrue));
      expect([for (final p in [boss, registrar, clerk]) (p.canDelete, p.canManageTeam)], [(true, true), (true, false), (false, false)]);
    });
  });

  group('older data', () {
    test('a database from the first version opens with every record', () async {
      final dir = await Directory.systemTemp.createTemp('old_db');
      final path = '${dir.path}/cardioreg.db';
      // Version 1 exactly as it was made: no saved groups yet.
      final old = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(
              version: 1,
              singleInstance: false,
              onCreate: (d, _) async {
                await d.execute('CREATE TABLE cases(id TEXT PRIMARY KEY, mrn TEXT, name TEXT, surgery_date TEXT, procedure TEXT, '
                    "data TEXT NOT NULL, unverified TEXT NOT NULL DEFAULT '[]', completeness INTEGER NOT NULL DEFAULT 0, "
                    'created_at TEXT NOT NULL, updated_at TEXT NOT NULL, created_by TEXT, updated_by TEXT, deleted INTEGER NOT NULL DEFAULT 0)');
                await d.execute('CREATE INDEX cases_mrn ON cases(mrn)');
                await d.execute('CREATE TABLE people(id TEXT PRIMARY KEY, name TEXT NOT NULL, role TEXT NOT NULL, salt TEXT NOT NULL, '
                    'pin_hash TEXT NOT NULL, created_at TEXT NOT NULL, removed INTEGER NOT NULL DEFAULT 0)');
                await d.execute('CREATE TABLE audit(id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT NOT NULL, person TEXT, '
                    'action TEXT NOT NULL, case_id TEXT, detail TEXT)');
                await d.insert('cases', {
                  'id': 'old', 'mrn': 'OLD-1', 'name': 'Test Old', 'data': '{"mrn":"OLD-1","name":"Test Old","age":70}', 'unverified': '["age"]',
                  'created_at': '2026-11-14T00:00:00Z', 'updated_at': '2026-11-14T00:00:00Z', 'created_by': boss.name,
                });
              }));
      await old.close();
      final now = await openPlain(path: path, create: false);
      final s = Store.on(now);
      expect((await s.cases()).single.data['age'], 70);
      await s.saveCohort('g', '{}', boss);
      expect(await s.cohorts(), hasLength(1));
      await now.close();
      await dir.delete(recursive: true);
    });

    test('a backup file from December 2026 opens and brings everything back', () async {
      final snap = await BackupCodec.decode(File('test/fixtures/backup-dec-2026.crbackup').readAsBytesSync(), 'old backup 2026');
      expect(await store.wouldRestore(snap), 2);
      expect(await store.merge(snap, null), (2, 1));
      final c = (await store.cases()).single;
      expect([c.name, c.data['grafts'], c.unverified], ['Test Patient One', [{'conduit': 'LIMA', 'target': 'LAD'}], {'phone'}]);
      expect((await store.deletedCases()).single.name, 'Test Patient Two');
      expect(await store.checkPin((await store.people()).single, '123456'), isTrue);
      expect(await store.cohorts(), hasLength(1));
      expect(await auditActions(), contains('create'));
    });

    test('no field of the registry has gone or changed its type', () {
      final now = {for (final s in Fields.sections) for (final f in s.fields) '${s.id} ${f.k} ${f.type}'};
      final then = File('test/fixtures/fields-dec-2026.txt').readAsLinesSync();
      expect(then.length, greaterThan(230));
      expect(then.where((f) => !now.contains(f)), isEmpty);
    });
  });

  group('backup and restore', () {
    test('a full round trip through the encrypted file', () async {
      final p = await store.addPerson('Dr. A', Roles.consultant, '123456', null);
      final c = await store.create(cabg(), p);
      final file = await BackupCodec.encode(await store.snapshot(), 'pw 12345678');

      final otherDb = await openPlain();
      final other = Store.on(otherDb);
      await other.merge(await BackupCodec.decode(file, 'pw 12345678'), null);
      expect(jsonEncode((await other.cases()).single.data), jsonEncode(c.data));
      expect(jsonEncode(await otherDb.query('cases')), jsonEncode(await db.query('cases')));
      await otherDb.close();
    });
    test('never replaces a newer record with an older one, and deletes nothing', () async {
      final c = await store.create(cabg(), boss);
      final snap = await store.snapshot();
      await Future<void>.delayed(const Duration(milliseconds: 5));
      c.data['age'] = 63;
      await store.save(c, boss, changed: ['age']);
      final extra = await store.create(cabg(mrn: 'NEW'), boss);
      expect(await store.wouldRestore(snap), 0);
      expect(await store.merge(snap, boss), (0, 0));
      expect({for (final x in await store.cases()) x.id: x.data['age']}, {c.id: 63, extra.id: 62});
    });
    test('restoring twice changes nothing the second time', () async {
      final p = await store.addPerson('Dr. A', Roles.consultant, '123456', null);
      await store.create(cabg(), p);
      final snap = jsonDecode(jsonEncode(await store.snapshot())) as Map<String, Object?>;
      final before = (await store.auditLog()).length;
      await store.merge(snap, p);
      expect([(await store.cases()).length, (await store.people()).length], [1, 1]);
      expect((await store.auditLog()).length, before + 1);
    });
  });

  test('every change asks for a backup and tells the screens', () async {
    var asked = 0;
    Store.onChange = () => asked++;
    addTearDown(() => Store.onChange = null);
    final before = Store.revision.value;
    final c = await store.create(cabg(), boss);
    await store.delete(c, boss);
    expect(asked, 2);
    expect(Store.revision.value, before + 2);
  });
}
