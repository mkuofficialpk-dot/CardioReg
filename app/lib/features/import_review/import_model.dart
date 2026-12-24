import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../data/icu.dart';
import '../../data/import_parser.dart';
import '../../domain/domain.dart';
import '../../fields.dart';

/// How a value of the file stands to the record: another value there, nothing there, or the same.
enum Difference { different, fresh, same }

typedef ImportRow = ({String key, Difference kind});

/// The last check before values from a file go into a record. Nothing is written before [apply].
class ImportModel extends ChangeNotifier {
  ImportModel(
    this._patients,
    this._audit,
    this._person, {
    this.target,
    this.confirmedKeys = const {},
    this.sourceLabel = 'Claude',
    required Future<Map<String, double>> Function() strengths,
  }) : _strengths = strengths;

  final PatientRepository _patients;
  final AuditLog _audit;
  final Person _person;
  final Future<Map<String, double>> Function() _strengths;

  /// The open record the values go into; null finds or makes one by the MR number.
  final CaseRecord? target;

  /// Values the doctor already confirmed in the reader: they go in as confirmed.
  final Set<String> confirmedKeys;
  final String sourceLabel;

  ImportResult? result;

  /// Why the pasted text could not be read.
  String? error;

  /// The patient's record on this device, found by the MR number.
  CaseRecord? known;

  /// The values of a known patient belong to another operation.
  bool newOperation = false;

  /// The file's MR number is not the record's, and nobody has said yet that it is the same patient.
  bool wrongPatient = false;

  /// For a different value: true takes the file's, false keeps the record's.
  final choices = <String, bool>{};
  Difference tab = Difference.different;
  bool busy = false;
  bool _closed = false;
  List<ImportRow> rows = const [];

  String get mrn => (result?.values['mrn'] ?? '').toString().trim();

  /// What the values are compared with.
  CaseRecord? get against => target ?? (newOperation ? null : known);
  bool isConfirmed(String key) => confirmedKeys.contains(key);
  List<ImportRow> of(Difference kind) => [for (final r in rows) if (r.kind == kind) r];

  void readText(String text) {
    try {
      use(ImportParser.parse(text));
    } on ImportError catch (e) {
      fail(e.message);
    }
  }

  void fail(String message) {
    error = message;
    _tell();
  }

  Future<void> use(ImportResult r) async {
    final number = (r.values['mrn'] ?? '').toString().trim().toUpperCase();
    CaseRecord? found;
    if (target == null && number.isNotEmpty) {
      found = (await _patients.byMrn(number, _person)).records.firstOrNull;
    }
    result = r;
    error = null;
    known = found;
    newOperation = false;
    final own = target?.mrn.trim().toUpperCase() ?? '';
    wrongPatient = own.isNotEmpty && number.isNotEmpty && own != number;
    _compare();
  }

  void confirmPatient() {
    wrongPatient = false;
    _tell();
  }

  void putInto({required bool newOperation}) {
    this.newOperation = newOperation;
    _compare();
  }

  void show(Difference d) {
    tab = d;
    _tell();
  }

  void choose(String key, {required bool fromFile}) {
    choices[key] = fromFile;
    _tell();
  }

  /// Every value of the file in the order of the form.
  void _compare() {
    final now = against?.data ?? const <String, Object?>{};
    choices.clear();
    rows = [
      for (final f in Fields.byKey.values)
        if (result!.values.containsKey(f.k))
          (
            key: f.k,
            kind: !filled(now[f.k])
                ? Difference.fresh
                : _same(now[f.k], result!.values[f.k])
                    ? Difference.same
                    : Difference.different
          ),
    ];
    tab = of(Difference.different).isNotEmpty ? Difference.different : Difference.fresh;
    _tell();
  }

  static bool _same(Object? a, Object? b) => '$a' == '$b' || jsonEncode(a) == jsonEncode(b);

  /// Different values that still wait for a choice.
  int get undecided => of(Difference.different).where((r) => !choices.containsKey(r.key)).length;

  /// The values that go into the record.
  List<String> get taken => [
        for (final r in rows)
          if (r.kind == Difference.fresh || (r.kind == Difference.different && choices[r.key] == true)) r.key,
      ];

  Map<String, Object?>? get icu => result?.icu;
  int get icuRows => icu == null ? 0 : const ['readings', 'events', 'labs', 'fluids'].fold(0, (n, k) => n + ((icu![k] as List?)?.length ?? 0));

  /// How the ICU sheet would join the one already in the record.
  IcuMerge? get icuPreview => icu == null ? null : mergeIcu(icuOf(against?.data ?? const {}), icu!, defaultStrengths());

  /// Same values the doctor confirmed in the reader while the record still has them as "to check".
  Iterable<String> get _nowConfirmed => [
        for (final r in rows)
          if (r.kind == Difference.same && isConfirmed(r.key) && (against?.unverified.contains(r.key) ?? false)) r.key,
      ];

  bool get canApply => result != null && !wrongPatient && undecided == 0 && !busy && (taken.isNotEmpty || icuRows > 0 || _nowConfirmed.isNotEmpty);

  /// Writes the values and answers the record; null when it could not be saved.
  Future<CaseRecord?> apply() async {
    if (!canApply) return null;
    busy = true;
    _tell();
    try {
      final take = taken, into = against;
      final values = {for (final k in take) k: result!.values[k]};
      final toCheck = {for (final k in take) if (!isConfirmed(k)) k};
      final CaseRecord record;
      if (into != null) {
        record = into.copy();
        record.data.addAll(values);
        record.unverified
          ..removeAll(take)
          ..removeAll(_nowConfirmed)
          ..addAll(toCheck);
        if (icu != null) {
          record.data['_icu'] = mergeIcu(icuOf(record.data), icu!, await _strengths()).icu;
          if (icuHasUnchecked(record.data)) record.unverified.add('_icu');
        }
        await _patients.save(record, _person);
      } else {
        final data = <String, Object?>{
          'surgeon': _person.name,
          'entered_by': _person.name,
          if (known != null)
            for (final k in patientKeys)
              if (filled(known!.data[k])) k: known!.data[k],
          ...values,
          if (icu != null) '_icu': mergeIcu(null, icu!, await _strengths()).icu,
        };
        record = await _patients.create(data, _person, unverified: {...toCheck, if (icuHasUnchecked(data)) '_icu'});
      }
      try {
        await _audit.add(_person, 'import',
            caseId: record.id,
            detail: '$sourceLabel: ${take.length} values${icu == null ? '' : ' + ICU flow sheet (${describeIcu(icu!)})'}');
      } catch (_) {
        // The record is saved, with its own line in the log. Asking to try again would add the patient twice.
      }
      return record;
    } catch (_) {
      busy = false;
      _tell();
      return null;
    }
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
