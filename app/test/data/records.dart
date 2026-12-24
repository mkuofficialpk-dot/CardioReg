// Made-up records and a real (unencrypted) SQLite database for the safety tests.

import 'dart:io';

import 'package:cardioreg/data/store.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/fields.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const boss = Person('p1', 'Dr. Test Boss', Roles.consultant);
const registrar = Person('p2', 'Dr. Test Registrar', Roles.registrar);
const otherRegistrar = Person('p3', 'Dr. Test Other', Roles.registrar);
const clerk = Person('p4', 'Test Clerk', Roles.entry);

void loadFields() => Fields.loadFromString(File('assets/fields.json').readAsStringSync());

/// [sameIsolate]: for screen tests, where answers from another isolate never arrive.
Future<Database> openPlain({String path = inMemoryDatabasePath, bool create = true, bool sameIsolate = false}) {
  sqfliteFfiInit();
  return (sameIsolate ? databaseFactoryFfiNoIsolate : databaseFactoryFfi).openDatabase(path,
      options: OpenDatabaseOptions(
          version: Store.schemaVersion, onCreate: create ? Store.createTables : null, onUpgrade: Store.upgrade, singleInstance: false));
}

/// A complete, made-up operation.
Map<String, Object?> cabg({String mrn = 'TEST-0001', String name = 'Test Patient One', String? surgeon, String surgery = '2026-10-01'}) => {
      'mrn': mrn,
      'name': name,
      'age': 62,
      'sex': 'Male',
      'phone': '0300-0000000',
      'height_cm': 170,
      'weight_kg': 80,
      'procedure_category': 'Isolated CABG',
      'surgery_date': surgery,
      'discharge_status': 'Alive',
      'surgeon': surgeon ?? boss.name,
    };
