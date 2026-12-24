// The lock behind the buttons: what each role gets from the repositories, whatever a screen asks for.

import 'package:cardioreg/app/services.dart';
import 'package:cardioreg/data/store.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'records.dart';

void main() {
  late Database db;
  late AppServices app;
  setUpAll(loadFields);
  setUp(() async {
    db = await openPlain();
    app = AppServices.local(Store.on(db));
  });
  tearDown(() => db.close());

  final refused = throwsA(isA<NotAllowed>());

  test('a registrar gets only their own cases, everywhere', () async {
    final theirs = await app.patients.create(cabg(mrn: 'A'), registrar);
    final other = await app.patients.create(cabg(mrn: 'B'), boss);
    expect([for (final c in await app.patients.all(registrar)) c.id], [theirs.id]);
    expect(await app.patients.all(clerk), hasLength(2));

    final found = await app.patients.byMrn('b', registrar);
    expect((found.records.length, found.hidden), (0, true));
    expect((await app.patients.byMrn('b', boss)).hidden, isFalse);
    expect((await app.patients.byMrn('nothing', registrar)).hidden, isFalse);

    await app.patients.delete(other, boss);
    expect(await app.patients.deleted(registrar), isEmpty);
    await expectLater(app.patients.restore(other, registrar), refused);
    await expectLater(app.patients.deleteForever(other, registrar), refused);
    expect(await app.patients.deleted(boss), hasLength(1));
  });

  test('data entry cannot delete, but can save', () async {
    final c = await app.patients.create(cabg(), boss);
    await expectLater(app.patients.delete(c, clerk), refused);
    await expectLater(app.patients.deleteForever(c, clerk), refused);
    await app.patients.save(c, clerk, changed: ['age']);
    expect(await app.patients.count(), 1);
  });

  test('a registrar who hands a case to another surgeon can still save it, and undo deleting it', () async {
    final c = await app.patients.create(cabg(surgeon: registrar.name), boss);
    c.data['surgeon'] = otherRegistrar.name;
    await app.patients.save(c, registrar, changed: ['surgeon']);
    await app.patients.delete(c, registrar);
    await app.patients.restore(c, registrar);
    expect(await app.patients.all(otherRegistrar), hasLength(1));
  });

  test('only the consultant changes the team, and nobody removes themselves', () async {
    final first = await app.team.add('Dr. First', Roles.consultant, '111111', null);
    await expectLater(app.team.add('Dr. X', Roles.consultant, '222222', null), refused);
    await expectLater(app.team.add('Dr. X', Roles.consultant, '222222', registrar), refused);
    final second = await app.team.add('Dr. Second', Roles.registrar, '222222', first);
    await expectLater(app.team.remove(first, second), refused);
    await expectLater(app.team.remove(first, first), refused);
    await app.team.remove(second, first);
    expect(await app.team.people(), hasLength(1));
  });

  test('a backup is restored without signing in only on a new device', () async {
    final snap = await app.backups.snapshot();
    await app.backups.merge(snap, null);
    await app.team.add('Dr. First', Roles.consultant, '111111', null);
    await expectLater(app.backups.merge(snap, null), refused);
  });

  test('a record and its audit line are saved together, or not at all', () async {
    final c = await app.patients.create(cabg(), boss);
    await db.execute('DROP TABLE audit');
    c.data['age'] = 99;
    await expectLater(app.patients.save(c, boss, changed: ['age']), throwsA(anything));
    await expectLater(app.patients.delete(c, boss), throwsA(anything));
    expect((await app.patients.all(boss)).single.data['age'], 62);
  });
}
