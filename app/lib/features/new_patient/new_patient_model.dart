import 'package:flutter/foundation.dart';

import '../../domain/domain.dart';
import '../../fields.dart';

/// How the new record gets its values.
enum FillWay { type, pages, scan, claude }

/// Adding a patient: the MR number is looked up first, so that nobody is entered twice.
class NewPatientModel extends ChangeNotifier {
  NewPatientModel(this._patients, this._person);
  final PatientRepository _patients;
  final Person _person;

  String _mrn = '', name = '';
  String? procedure;
  FillWay way = FillWay.type;

  /// Creating the record now.
  bool busy = false;

  /// The records with this MR number that this person may open, newest first.
  List<CaseRecord> found = const [];

  /// Registered by another surgeon: said so, without showing whose.
  bool elsewhere = false;

  /// The look-up itself failed: the record can still be made, but nothing is said about old patients.
  bool lookupFailed = false;

  bool _looking = false, _closed = false;
  int _lookup = 0;

  String get mrn => _mrn.trim().toUpperCase();
  bool get hasMrn => mrn.length >= 2;

  /// Nobody has this number, as far as it is looked up.
  bool get isNew => hasMrn && !elsewhere && found.isEmpty;

  /// A scanned form and Claude's reply bring their own MR number; typing and adding pages need one first.
  bool get needsMrn => way == FillWay.type || way == FillWay.pages;
  bool get canContinue => !busy && (!needsMrn || isNew && !_looking);

  Future<void> typeMrn(String text) async {
    _mrn = text;
    _looking = true;
    _tell();
    final n = ++_lookup;
    MrnMatches? m;
    try {
      m = await _patients.byMrn(text, _person);
    } catch (_) {}
    // A slower answer for an earlier number is dropped.
    if (n != _lookup) return;
    _looking = false;
    lookupFailed = m == null;
    found = m?.records ?? const [];
    elsewhere = m != null && m.hidden && m.records.isEmpty;
    _tell();
  }

  void toggleProcedure(String p) {
    procedure = procedure == p ? null : p;
    _tell();
  }

  void choose(FillWay w) {
    way = w;
    _tell();
  }

  /// Creates the record. [from]: another operation of a known patient, whose own details are copied.
  /// Null when it could not be saved.
  Future<CaseRecord?> create({CaseRecord? from}) async {
    if (busy) return null;
    busy = true;
    _tell();
    try {
      return await _patients.create({
        'mrn': mrn,
        if (name.trim().isNotEmpty) 'name': name.trim(),
        if (procedure != null) 'procedure_category': procedure,
        'surgeon': _person.name,
        'entered_by': _person.name,
        if (from != null)
          for (final k in patientKeys)
            if (filled(from.data[k])) k: from.data[k],
      }, _person);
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
