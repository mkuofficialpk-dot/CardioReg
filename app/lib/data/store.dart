import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../calc/scores.dart';
import '../fields.dart';
import 'reports.dart';

const _uuid = Uuid();

const secureStorage = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

/// Small settings kept in the Android Keystore-backed storage.
class Prefs {
  static Future<String?> get(String k) => secureStorage.read(key: k);
  static Future<void> set(String k, String? v) =>
      v == null ? secureStorage.delete(key: k) : secureStorage.write(key: k, value: v);

  static Future<DateTime?> lastBackup() async => DateTime.tryParse(await get('last_backup') ?? '');
  static Future<String?> backupPassword() => get('backup_password');
  /// Allowed by default during the testing period; the consultant can block them in Settings › Security.
  static Future<bool> allowScreenshots() async => await get('allow_screenshots') != '0';
}

String nowIso() => DateTime.now().toUtc().toIso8601String();

/// Keys copied when the same patient has another operation.
const patientKeys = [
  'mrn', 'name', 'guardian', 'age', 'sex', 'phone', 'city', 'residence', 'education', 'occupation', 'payment',
  'height_cm', 'weight_kg', 'rheumatic_history', 'hep_b', 'hep_c',
];

class Person {
  final String id, name, role;
  const Person(this.id, this.name, this.role);
  bool get canDelete => role == Roles.consultant || role == Roles.registrar;
  bool get canManageTeam => role == Roles.consultant;

  /// Registrars see only cases they entered, operated or assisted. Everyone else sees all.
  bool canSee(CaseRecord c) =>
      role != Roles.registrar || c.createdBy == name || c.data['surgeon'] == name || c.data['assistant'] == name;
  String get initials {
    final parts = name.replaceAll('Dr.', '').trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }
}

class Roles {
  static const consultant = 'Consultant · full access';
  static const registrar = 'Registrar · own cases';
  static const entry = 'Data entry only';
  static const all = [consultant, registrar, entry];
}

class CaseRecord {
  final String id;
  Map<String, Object?> data;
  Set<String> unverified;
  String createdAt, updatedAt;
  String? createdBy, updatedBy;

  CaseRecord(this.id, this.data, this.unverified, this.createdAt, this.updatedAt, this.createdBy, this.updatedBy);

  String get mrn => (data['mrn'] ?? '').toString();
  String get name => (data['name'] ?? '').toString();
  String get procedure => (data['procedure_category'] ?? '').toString();
  String get surgeryDate => (data['surgery_date'] ?? '').toString();

  bool applies(SectionDef s) => Fields.sectionApplies(s.id, data['procedure_category'], data['pump']);

  /// Filled / applicable input fields.
  ({int filled, int total}) progress([SectionDef? only]) {
    var f = 0, t = 0;
    for (final s in only == null ? Fields.sections : [only]) {
      if (!applies(s)) continue;
      for (final d in s.fields) {
        if (!d.isInput) continue;
        t++;
        if (filled(data[d.k])) f++;
      }
    }
    return (filled: f, total: t);
  }

  int get completeness {
    final p = progress();
    return p.total == 0 ? 0 : (p.filled * 100 / p.total).round();
  }

  CaseStatus get status {
    if (unverified.isNotEmpty) return CaseStatus.check;
    if (!filled(data['surgery_date'])) return CaseStatus.draft;
    final fu = nextFollowup(data);
    if (fu != null && !fu.due.isAfter(DateTime.now())) return CaseStatus.followup;
    if (filled(data['discharge_status'])) return CaseStatus.complete;
    return CaseStatus.inProgress;
  }

  String get statusLabel => switch (status) {
        CaseStatus.check => '${unverified.length} ${unverified.length == 1 ? 'value' : 'values'} to check',
        CaseStatus.draft => 'Draft',
        CaseStatus.followup => 'Follow-up due',
        CaseStatus.complete => 'Complete',
        CaseStatus.inProgress => '$completeness% filled',
      };

  CaseRecord copy() => CaseRecord(id, jsonDecode(jsonEncode(data)) as Map<String, Object?>, {...unverified}, createdAt,
      updatedAt, createdBy, updatedBy);
}

enum CaseStatus { check, draft, followup, complete, inProgress }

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
  static Store get i => _instance!;

  @visibleForTesting
  static set i(Store s) => _instance = s;

  static const _secure = secureStorage;

  static Future<Store> open() async {
    if (_instance != null) return _instance!;
    var key = await _secure.read(key: 'db_key');
    if (key == null) {
      final r = Random.secure();
      key = base64Url.encode(List<int>.generate(32, (_) => r.nextInt(256)));
      await _secure.write(key: 'db_key', value: key);
    }
    final path = p.join(await getDatabasesPath(), 'cardioreg.db');
    final db = await openDatabase(path, password: key, version: schemaVersion, onUpgrade: upgrade, onCreate: createTables);
    return _instance = Store._(db);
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

  Future<CaseRecord> create(Map<String, Object?> data, Person by) async {
    final t = nowIso();
    final c = CaseRecord(_uuid.v4(), {...data}, {}, t, t, by.name, by.name);
    await save(c, by, audit: false);
    await log(by, 'create', c.id, c.mrn);
    return c;
  }

  Future<void> save(CaseRecord c, Person by, {bool audit = true, Iterable<String> changed = const []}) async {
    recalc(c.data);
    c.updatedAt = nowIso();
    c.updatedBy = by.name;
    await _db.insert(
        'cases',
        {
          'id': c.id, 'mrn': c.mrn.trim(), 'name': c.name.trim(), 'surgery_date': c.surgeryDate, 'procedure': c.procedure,
          'data': jsonEncode(c.data), 'unverified': jsonEncode(c.unverified.toList()), 'completeness': c.completeness,
          'created_at': c.createdAt, 'updated_at': c.updatedAt, 'created_by': c.createdBy, 'updated_by': c.updatedBy,
          'deleted': 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
    if (audit && changed.isNotEmpty) await log(by, 'edit', c.id, changed.join(', '));
    _changed();
  }

  /// Soft delete: the record leaves every list but stays recoverable in the database.
  Future<void> delete(CaseRecord c, Person by) async {
    await _db.update('cases', {'deleted': 1, 'updated_at': nowIso(), 'updated_by': by.name},
        where: 'id = ?', whereArgs: [c.id]);
    await log(by, 'delete', c.id, c.mrn);
    _changed();
  }

  /// Removes a record from the tablet for good (only from Recently deleted).
  Future<void> deleteForever(CaseRecord c, Person by) async {
    await _db.delete('cases', where: 'id = ? AND deleted = 1', whereArgs: [c.id]);
    await log(by, 'deleted forever', c.id, c.mrn);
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
    await _db.update('cases', {'deleted': 0, 'updated_at': nowIso(), 'updated_by': by.name},
        where: 'id = ?', whereArgs: [c.id]);
    await log(by, 'restore', c.id, c.mrn);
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

  Future<void> log(Person by, String action, String? caseId, String? detail) =>
      _db.insert('audit', {'at': nowIso(), 'person': by.name, 'action': action, 'case_id': caseId, 'detail': detail});

  Future<List<Map<String, Object?>>> auditLog({int limit = 200}) =>
      _db.query('audit', orderBy: 'id DESC', limit: limit);

  Future<int> caseCount() async {
    final r = await _db.rawQuery('SELECT COUNT(*) AS n FROM cases WHERE deleted = 0');
    return (r.first['n'] as num?)?.toInt() ?? 0;
  }
}
