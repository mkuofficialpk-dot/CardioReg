import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../calc/scores.dart';
import '../domain/domain.dart';
import 'prefs.dart';

const _uuid = Uuid();

String nowIso() => DateTime.now().toUtc().toIso8601String();

/// The records are on the device, but the key that opens them is not in the Keystore any more.
class DatabaseKeyMissing implements Exception {
  const DatabaseKeyMissing();
  @override
  String toString() => 'The key of the saved records is missing on this device.';
}

/// Encrypted on-device storage (SQLCipher). The database key is random and kept in the Android Keystore.
class Store {
  Store._(this._db);

  /// For tests: the same statements on a plain SQLite database.
  @visibleForTesting
  Store.on(this._db);
  final Database _db;
  static Store? _instance;

  /// Told after every change (automatic backup listens).
  static void Function()? onChange;
  static void _changed() {
    onChange?.call();
    revision.value++;
  }

  /// Goes up after every change, for screens that show counts (the phone's Patients badge).
  static final revision = ValueNotifier<int>(0);

  static const _secure = secureStorage;

  static Future<Store> open() async {
    if (_instance != null) return _instance!;
    final path = await _path();
    final key = await keyFor(path);
    final db = await openDatabase(path, password: key, version: schemaVersion, onUpgrade: upgrade, onCreate: createTables);
    return _instance = Store._(db);
  }

  static Future<String> _path() async => p.join(await getDatabasesPath(), 'cardioreg.db');

  /// The saved key, or a new one on a device without records. Records whose key is gone are never given a new
  /// key: that would hide the real problem.
  @visibleForTesting
  static Future<String> keyFor(String path) async {
    final saved = await _secure.read(key: 'db_key');
    if (saved != null) return saved;
    if (await File(path).exists()) throw const DatabaseKeyMissing();
    final r = Random.secure();
    final key = base64Url.encode(List<int>.generate(32, (_) => r.nextInt(256)));
    await _secure.write(key: 'db_key', value: key);
    return key;
  }

  /// Renames a database that can't be opened, so the app can start empty and take a backup. Nothing is deleted.
  static Future<void> setAside() async => setFileAside(await _path());

  @visibleForTesting
  static Future<void> setFileAside(String path) async {
    final at = DateTime.now().millisecondsSinceEpoch;
    for (final end in ['', '-wal', '-shm', '-journal']) {
      final f = File('$path$end');
      if (await f.exists()) await f.rename('$path.$at.old$end');
    }
  }

  static const schemaVersion = 2;

  @visibleForTesting
  static Future<void> upgrade(Database db, int from, int to) async {
    if (from < 2) await _createCohorts(db);
  }

  @visibleForTesting
  static Future<void> createTables(Database db, int version) async {
    await _createCohorts(db);
    await db.execute('''CREATE TABLE cases(
        id TEXT PRIMARY KEY, mrn TEXT, name TEXT, surgery_date TEXT, procedure TEXT,
        data TEXT NOT NULL, unverified TEXT NOT NULL DEFAULT '[]', completeness INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL, created_by TEXT, updated_by TEXT,
        deleted INTEGER NOT NULL DEFAULT 0)''');
    await db.execute('CREATE INDEX cases_mrn ON cases(mrn)');
    await db.execute('''CREATE TABLE people(
        id TEXT PRIMARY KEY, name TEXT NOT NULL, role TEXT NOT NULL, salt TEXT NOT NULL, pin_hash TEXT NOT NULL,
        created_at TEXT NOT NULL, removed INTEGER NOT NULL DEFAULT 0)''');
    await db.execute('''CREATE TABLE audit(
        id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT NOT NULL, person TEXT, action TEXT NOT NULL,
        case_id TEXT, detail TEXT)''');
  }

  static Future<void> _createCohorts(Database db) => db.execute('''CREATE TABLE IF NOT EXISTS cohorts(
        id TEXT PRIMARY KEY, name TEXT NOT NULL, rules TEXT NOT NULL, created_by TEXT, created_at TEXT NOT NULL)''');

  // ---------- Saved groups (filter rules) ----------

  Future<List<Map<String, Object?>>> cohorts() => _db.query('cohorts', orderBy: 'created_at DESC');

  Future<void> saveCohort(String name, String rules, Person by) async {
    await _db.insert('cohorts', {'id': _uuid.v4(), 'name': name.trim(), 'rules': rules, 'created_by': by.name, 'created_at': nowIso()});
    await log(by, 'group saved', null, name.trim());
    _changed();
  }

  Future<void> deleteCohort(String id, Person by) async {
    await _db.delete('cohorts', where: 'id = ?', whereArgs: [id]);
    _changed();
  }

  // ---------- Cases ----------

  CaseRecord _fromRow(Map<String, Object?> r) => CaseRecord(
        r['id'] as String,
        (jsonDecode(r['data'] as String) as Map).cast<String, Object?>(),
        ((jsonDecode(r['unverified'] as String) as List).map((e) => e.toString())).toSet(),
        r['created_at'] as String,
        r['updated_at'] as String,
        r['created_by'] as String?,
        r['updated_by'] as String?,
      );

  Future<List<CaseRecord>> cases() async {
    final rows = await _db.query('cases', where: 'deleted = 0', orderBy: 'surgery_date DESC, updated_at DESC');
    return rows.map(_fromRow).toList();
  }

  /// Soft-deleted records, newest deletion first.
  Future<List<CaseRecord>> deletedCases() async {
    final rows = await _db.query('cases', where: 'deleted = 1', orderBy: 'updated_at DESC');
    return rows.map(_fromRow).toList();
  }

  Future<List<CaseRecord>> byMrn(String mrn) async {
    final m = mrn.trim().toUpperCase();
    if (m.isEmpty) return [];
    final rows = await _db.query('cases',
        where: 'deleted = 0 AND UPPER(TRIM(mrn)) = ?', whereArgs: [m], orderBy: 'surgery_date DESC');
    return rows.map(_fromRow).toList();
  }

  Future<CaseRecord> create(Map<String, Object?> data, Person by, {Set<String> unverified = const {}}) async {
    final t = nowIso();
    final c = CaseRecord(_uuid.v4(), {...data}, {...unverified}, t, t, by.name, by.name);
    await _write(c, by, action: 'create', detail: c.mrn);
    return c;
  }

  Future<void> save(CaseRecord c, Person by, {Iterable<String> changed = const []}) =>
      _write(c, by, action: changed.isEmpty ? null : 'edit', detail: changed.join(', '));

  /// The record and its line in the audit log: both are saved, or neither.
  Future<void> _write(CaseRecord c, Person by, {String? action, String? detail}) async {
    recalc(c.data);
    c.updatedAt = nowIso();
    c.updatedBy = by.name;
    final row = {
          'id': c.id, 'mrn': c.mrn.trim(), 'name': c.name.trim(), 'surgery_date': c.surgeryDate, 'procedure': c.procedure,
          'data': jsonEncode(c.data), 'unverified': jsonEncode(c.unverified.toList()), 'completeness': c.completeness,
          'created_at': c.createdAt, 'updated_at': c.updatedAt, 'created_by': c.createdBy, 'updated_by': c.updatedBy,
          'deleted': 0,
        };
    await _db.transaction((tx) async {
      await tx.insert('cases', row, conflictAlgorithm: ConflictAlgorithm.replace);
      if (action != null) await log(by, action, c.id, detail, on: tx);
    });
    _changed();
  }

  /// Soft delete: the record leaves every list but stays recoverable in the database.
  Future<void> delete(CaseRecord c, Person by) async {
    await _mark(c, by, deleted: 1, action: 'delete');
    _changed();
  }

  Future<void> _mark(CaseRecord c, Person by, {required int deleted, required String action}) => _db.transaction((tx) async {
        await tx.update('cases', {'deleted': deleted, 'updated_at': nowIso(), 'updated_by': by.name},
            where: 'id = ?', whereArgs: [c.id]);
        await log(by, action, c.id, c.mrn, on: tx);
      });

  /// Removes a record from the tablet for good (only from Recently deleted).
  Future<void> deleteForever(CaseRecord c, Person by) async {
    await _db.transaction((tx) async {
      await tx.delete('cases', where: 'id = ? AND deleted = 1', whereArgs: [c.id]);
      await log(by, 'deleted forever', c.id, c.mrn, on: tx);
    });
    _changed();
  }

  /// How many records in a backup are missing here or newer than here (what a restore would bring back).
  Future<int> wouldRestore(Map<String, Object?> snap) async {
    var n = 0;
    for (final raw in (snap['cases'] as List? ?? const [])) {
      final r = raw as Map;
      final have = await _db.query('cases', columns: ['updated_at'], where: 'id = ?', whereArgs: [r['id']]);
      if (have.isEmpty || '${have.first['updated_at']}'.compareTo('${r['updated_at']}') < 0) n++;
    }
    return n;
  }

  Future<void> restore(CaseRecord c, Person by) async {
    await _mark(c, by, deleted: 0, action: 'restore');
    _changed();
  }

  // ---------- People & PIN ----------

  Future<List<Person>> people() async {
    final rows = await _db.query('people', where: 'removed = 0', orderBy: 'created_at');
    return rows.map((r) => Person(r['id'] as String, r['name'] as String, r['role'] as String)).toList();
  }

  static String _hash(String salt, String pin) {
    // 20k rounds of SHA-256 so a copied database file cannot be brute-forced instantly.
    List<int> h = utf8.encode('$salt:$pin');
    for (var i = 0; i < 20000; i++) {
      h = sha256.convert(h).bytes;
    }
    return base64.encode(h);
  }

  Future<Person> addPerson(String name, String role, String pin, Person? by) async {
    final r = Random.secure();
    final salt = base64.encode(List<int>.generate(16, (_) => r.nextInt(256)));
    final id = _uuid.v4();
    await _db.insert('people', {
      'id': id, 'name': name.trim(), 'role': role, 'salt': salt, 'pin_hash': _hash(salt, pin), 'created_at': nowIso(),
    });
    final p = Person(id, name.trim(), role);
    await log(by ?? p, 'person added', null, '${p.name} · $role');
    _changed();
    return p;
  }

  Future<void> removePerson(Person p, Person by) async {
    await _db.update('people', {'removed': 1}, where: 'id = ?', whereArgs: [p.id]);
    await log(by, 'person removed', null, p.name);
    _changed();
  }

  Future<bool> checkPin(Person p, String pin) async {
    final rows = await _db.query('people', columns: ['salt', 'pin_hash'], where: 'id = ?', whereArgs: [p.id]);
    if (rows.isEmpty) return false;
    final want = rows.first['pin_hash'] as String;
    final got = _hash(rows.first['salt'] as String, pin);
    var diff = want.length ^ got.length;
    for (var i = 0; i < want.length && i < got.length; i++) {
      diff |= want.codeUnitAt(i) ^ got.codeUnitAt(i);
    }
    return diff == 0;
  }

  // ---------- Backup ----------

  /// Everything needed to rebuild this tablet: all records (deleted ones too), the team with PIN hashes, the audit log.
  Future<Map<String, Object?>> snapshot() async => {
        'app': 'CardioReg',
        'version': 1,
        'created_at': nowIso(),
        'cases': await _db.query('cases'),
        'people': await _db.query('people'),
        'cohorts': await _db.query('cohorts'),
        'audit': await _db.query('audit', orderBy: 'id DESC', limit: 5000),
      };

  /// Adds a backup to this tablet without losing anything: a record is replaced only when the backup's copy is newer.
  /// Returns (records added or updated, people added).
  Future<(int, int)> merge(Map<String, Object?> snap, Person? by) async {
    var nCases = 0, nPeople = 0;
    final freshTablet = (await people()).isEmpty;
    await _db.transaction((tx) async {
      for (final raw in (snap['cases'] as List? ?? const [])) {
        final r = (raw as Map).cast<String, Object?>();
        final have = await tx.query('cases', columns: ['updated_at'], where: 'id = ?', whereArgs: [r['id']]);
        if (have.isEmpty || '${have.first['updated_at']}'.compareTo('${r['updated_at']}') < 0) {
          await tx.insert('cases', r, conflictAlgorithm: ConflictAlgorithm.replace);
          nCases++;
        }
      }
      for (final raw in (snap['people'] as List? ?? const [])) {
        final r = (raw as Map).cast<String, Object?>();
        final have = await tx.query('people', columns: ['id'], where: 'id = ?', whereArgs: [r['id']]);
        if (have.isEmpty) {
          await tx.insert('people', r);
          nPeople++;
        }
      }
      for (final raw in (snap['cohorts'] as List? ?? const [])) {
        final r = (raw as Map).cast<String, Object?>();
        await tx.insert('cohorts', r, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      // The old audit log comes across only onto a new, empty tablet (so repeated restores don't duplicate it).
      if (freshTablet) {
        for (final raw in (snap['audit'] as List? ?? const []).reversed) {
          final r = Map<String, Object?>.from(raw as Map)..remove('id');
          await tx.insert('audit', r);
        }
      }
    });
    if (by != null) await log(by, 'restore', null, '$nCases records, $nPeople people from backup of ${snap['created_at']}');
    _changed();
    return (nCases, nPeople);
  }

  // ---------- Audit ----------

  Future<void> log(Person by, String action, String? caseId, String? detail, {DatabaseExecutor? on}) =>
      (on ?? _db).insert('audit', {'at': nowIso(), 'person': by.name, 'action': action, 'case_id': caseId, 'detail': detail});

  Future<List<Map<String, Object?>>> auditLog({int limit = 200}) =>
      _db.query('audit', orderBy: 'id DESC', limit: limit);

  Future<int> caseCount() async {
    final r = await _db.rawQuery('SELECT COUNT(*) AS n FROM cases WHERE deleted = 0');
    return (r.first['n'] as num?)?.toInt() ?? 0;
  }
}
