// The repositories on this device's encrypted database. What a role may see and do is checked here, once.

import 'package:flutter/foundation.dart' show Listenable;

import '../domain/domain.dart';
import 'store.dart';

class LocalPatients implements PatientRepository {
  const LocalPatients(this._store);
  final Store _store;

  @override
  Listenable get changes => Store.revision;

  @override
  Future<List<CaseRecord>> all(Person viewer) async => (await _store.cases()).where(viewer.canSee).toList();

  @override
  Future<List<CaseRecord>> deleted(Person viewer) async => (await _store.deletedCases()).where(viewer.canSee).toList();

  @override
  Future<MrnMatches> byMrn(String mrn, Person viewer) async {
    final all = await _store.byMrn(mrn);
    final seen = all.where(viewer.canSee).toList();
    return (records: seen, hidden: seen.length < all.length);
  }

  @override
  Future<int> count() => _store.caseCount();

  @override
  Future<CaseRecord> create(Map<String, Object?> data, Person by, {Set<String> unverified = const {}}) =>
      _store.create(data, by, unverified: unverified);

  @override
  Future<void> save(CaseRecord record, Person by, {Iterable<String> changed = const []}) =>
      _store.save(record, by, changed: changed);

  @override
  Future<void> delete(CaseRecord record, Person by) async {
    if (!by.canDelete) throw const NotAllowed('deleting records');
    await _store.delete(record, by);
  }

  @override
  Future<void> restore(CaseRecord record, Person by) async {
    // Undo works even for a case that stopped being theirs while they edited it.
    bool deletedByThem(CaseRecord d) => d.id == record.id && d.updatedBy == by.name;
    if (!by.canSee(record) && !(await _store.deletedCases()).any(deletedByThem)) {
      throw const NotAllowed('restoring another surgeon’s record');
    }
    await _store.restore(record, by);
  }

  @override
  Future<void> deleteForever(CaseRecord record, Person by) async {
    if (!by.canDelete || !by.canSee(record)) throw const NotAllowed('deleting this record forever');
    await _store.deleteForever(record, by);
  }
}

class LocalTeam implements TeamRepository {
  const LocalTeam(this._store);
  final Store _store;

  @override
  Future<List<Person>> people() => _store.people();

  @override
  Future<Person> add(String name, String role, String pin, Person? by) async {
    if (by == null ? (await _store.people()).isNotEmpty : !by.canManageTeam) throw const NotAllowed('adding people');
    return _store.addPerson(name, role, pin, by);
  }

  @override
  Future<void> remove(Person person, Person by) async {
    if (!by.canManageTeam || person.id == by.id) throw const NotAllowed('removing this person');
    await _store.removePerson(person, by);
  }

  @override
  Future<bool> checkPin(Person person, String pin) => _store.checkPin(person, pin);
}

class LocalGroups implements GroupRepository {
  const LocalGroups(this._store);
  final Store _store;

  @override
  Future<List<Map<String, Object?>>> all() => _store.cohorts();
  @override
  Future<void> save(String name, String rules, Person by) => _store.saveCohort(name, rules, by);
  @override
  Future<void> delete(String id, Person by) => _store.deleteCohort(id, by);
}

class LocalAuditLog implements AuditLog {
  const LocalAuditLog(this._store);
  final Store _store;

  @override
  Future<void> add(Person by, String action, {String? caseId, String? detail}) => _store.log(by, action, caseId, detail);
  @override
  Future<List<Map<String, Object?>>> recent({int limit = 200}) => _store.auditLog(limit: limit);
}

class LocalBackups implements BackupRepository {
  const LocalBackups(this._store);
  final Store _store;

  @override
  Future<Map<String, Object?>> snapshot() => _store.snapshot();
  @override
  Future<int> wouldRestore(Map<String, Object?> snapshot) => _store.wouldRestore(snapshot);
  @override
  Future<(int, int)> merge(Map<String, Object?> snapshot, Person? by) async {
    if (by == null && (await _store.people()).isNotEmpty) throw const NotAllowed('restoring without signing in');
    return _store.merge(snapshot, by);
  }
}
