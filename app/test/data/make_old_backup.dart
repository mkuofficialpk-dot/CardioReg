// Made test/fixtures/backup-dec-2026.crbackup once, with the app as it was on 24 December 2026.
// Don't run it again: the file proves that backups made back then still open.

import 'dart:io';

import 'package:cardioreg/data/backup_codec.dart';
import 'package:cardioreg/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'records.dart';

void main() => test('make the backup file', () async {
      loadFields();
      final db = await openPlain();
      final store = Store.on(db);
      final person = await store.addPerson(boss.name, boss.role, '123456', null);
      final a = await store.create(cabg(), person);
      a.unverified.add('phone');
      a.data['grafts'] = [{'conduit': 'LIMA', 'target': 'LAD'}];
      await store.save(a, person, changed: ['grafts']);
      final b = await store.create(cabg(mrn: 'TEST-0002', name: 'Test Patient Two'), person);
      await store.delete(b, person);
      await store.saveCohort('CABG', '{"all":true,"rules":[]}', person);
      File('test/fixtures/backup-dec-2026.crbackup').writeAsBytesSync(await BackupCodec.encode(await store.snapshot(), 'old backup 2026'));
    });
