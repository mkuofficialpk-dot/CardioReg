import 'package:flutter/foundation.dart' show Listenable;

import 'case_record.dart';
import 'person.dart';

/// The step is not part of this person's role. The screens don't offer such a step; this is the lock behind them.
class NotAllowed implements Exception {
  const NotAllowed(this.what);
  final String what;
  @override
  String toString() => 'Your role does not allow this: $what.';
}

/// The records with one MR number that a person may open. [hidden]: there are some they may not.
typedef MrnMatches = ({List<CaseRecord> records, bool hidden});

/// Patient records. Every answer holds only what [Person.canSee] allows.
abstract interface class PatientRepository {
  /// Fires after every change.
  Listenable get changes;

  Future<List<CaseRecord>> all(Person viewer);

  /// Waiting under Recently deleted, newest first.
  Future<List<CaseRecord>> deleted(Person viewer);
  Future<MrnMatches> byMrn(String mrn, Person viewer);

  /// Records on this device, whoever may see them.
  Future<int> count();

  /// [unverified] names the values still to check, saved together with them so that none is ever stored as checked.
  Future<CaseRecord> create(Map<String, Object?> data, Person by, {Set<String> unverified = const {}});

  /// Saves the whole record; [changed] names the edited fields in the audit log.
  /// Never refused: what someone has typed must not be lost, even after they changed whose case it is.
  Future<void> save(CaseRecord record, Person by, {Iterable<String> changed = const []});

  /// To Recently deleted; [restore] brings it back.
  Future<void> delete(CaseRecord record, Person by);
  Future<void> restore(CaseRecord record, Person by);
  Future<void> deleteForever(CaseRecord record, Person by);
}

abstract interface class TeamRepository {
  Future<List<Person>> people();

  /// [by] is null only for the first person on a new device.
  Future<Person> add(String name, String role, String pin, Person? by);
  Future<void> remove(Person person, Person by);
  Future<bool> checkPin(Person person, String pin);
}

/// Saved groups of patients (filter rules, not patients).
abstract interface class GroupRepository {
  Future<List<Map<String, Object?>>> all();
  Future<void> save(String name, String rules, Person by);
  Future<void> delete(String id, Person by);
}

abstract interface class AuditLog {
  Future<void> add(Person by, String action, {String? caseId, String? detail});

  /// Newest first.
  Future<List<Map<String, Object?>>> recent({int limit = 200});
}

/// The contents of a backup file, before it is encrypted.
abstract interface class BackupRepository {
  Future<Map<String, Object?>> snapshot();

  /// How many records [merge] would bring back.
  Future<int> wouldRestore(Map<String, Object?> snapshot);

  /// Adds what is missing or newer; never removes anything. Returns (records, people).
  /// [by] is null only on a new device without people.
  Future<(int, int)> merge(Map<String, Object?> snapshot, Person? by);
}
