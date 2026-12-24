import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/domain.dart';
import '../../fields.dart';

enum PatientFilter {
  all('All'),
  check('Needs checking'),
  followup('Follow-up due'),
  draft('Drafts'),
  month('This month'),
  cabg('CABG'),
  valve('Valve');

  const PatientFilter(this.title);
  final String title;
}

/// Things to do that the search box also finds, by the words someone may type.
enum HomeAction {
  add(['new', 'add', 'patient', 'register']),
  followups(['follow', 'review', 'due', 'visit']),
  export(['export', 'excel', 'csv', 'pdf', 'log', 'evidence', 'dataset']),
  backup(['backup', 'back up', 'drive', 'save']),
  restore(['backup', 'back up', 'restore', 'recover']),
  showDue(['overdue', 'late']),
  showUnchecked(['check', 'unchecked', 'confirm', 'amber']);

  const HomeAction(this.words);
  final List<String> words;
}

/// The patients this person may see: one list for the home screen and for the number on its tab.
class PatientsModel extends ChangeNotifier {
  PatientsModel(this._patients, this._person,
      {required Future<DateTime?> Function() lastBackup, DateTime Function() now = DateTime.now, Duration settle = const Duration(milliseconds: 600)})
      : _lastBackup = lastBackup,
        _now = now,
        _settle = settle {
    _patients.changes.addListener(_changed);
  }

  final PatientRepository _patients;
  final Person _person;
  final Future<DateTime?> Function() _lastBackup;
  final DateTime Function() _now;

  /// Records save as they are typed, so the list is read again once things settle.
  final Duration _settle;
  Timer? _wait;
  int _reading = 0;
  bool _closed = false;

  List<CaseRecord>? _all;
  bool failed = false;
  DateTime? lastBackup;

  /// The last backup is known (or known to be missing).
  bool backupKnown = false;

  /// "Later" was tapped: the backup reminder stays away until the app is locked.
  bool backupLater = false;
  String query = '';
  PatientFilter filter = PatientFilter.all;

  bool get loading => _all == null && !failed;
  int get total => _all?.length ?? 0;

  /// Records with values still to check, for the number on the tab.
  int get toCheck => count(PatientFilter.check);
  int get dueSoon => followupsDueSoon(_all ?? const []);

  void _changed() {
    _wait?.cancel();
    _wait = Timer(_settle, load);
  }

  Future<void> load() async {
    _wait?.cancel();
    final n = ++_reading;
    try {
      final all = await _patients.all(_person);
      if (n != _reading) return; // a newer read is on its way
      _all = all;
      failed = false;
    } catch (_) {
      if (n != _reading) return;
      // The list shown before stays; only a first read that fails has nothing to show.
      failed = _all == null;
    }
    _tell();
    try {
      lastBackup = await _lastBackup();
    } catch (_) {
      // The list matters more than the reminder.
    }
    backupKnown = true;
    _tell();
  }

  void remindLater() {
    backupLater = true;
    _tell();
  }

  void search(String text) {
    query = text;
    _tell();
  }

  void show(PatientFilter f) {
    filter = f;
    _tell();
  }

  /// Out of the search and into one filter.
  void showOnly(PatientFilter f) {
    query = '';
    show(f);
  }

  bool get narrowed => query.trim().isNotEmpty || filter != PatientFilter.all;

  int count(PatientFilter f) => _all?.where((r) => _in(r, f)).length ?? 0;

  /// The filter and every word of the search, newest change first as the repository gives them.
  List<CaseRecord> get shown {
    final words = [for (final w in query.toLowerCase().split(RegExp(r'\s+'))) if (w.isNotEmpty) w];
    return [
      for (final r in _all ?? const <CaseRecord>[])
        if (_in(r, filter) && _has(r, words)) r,
    ];
  }

  bool _in(CaseRecord r, PatientFilter f) {
    switch (f) {
      case PatientFilter.all:
        return true;
      case PatientFilter.check:
        return r.status == CaseStatus.check;
      case PatientFilter.draft:
        return r.status == CaseStatus.draft;
      case PatientFilter.followup:
        return r.status == CaseStatus.followup;
      case PatientFilter.month:
        final d = DateTime.tryParse(r.surgeryDate), n = _now();
        return d != null && d.year == n.year && d.month == n.month;
      case PatientFilter.cabg:
        return r.procedure.contains('CABG');
      case PatientFilter.valve:
        return r.procedure.contains('Valve');
    }
  }

  static const _searched = [
    'procedure_details', 'surgeon', 'assistant', 'city', 'guardian', 'phone', 'cath_findings', 'valve_lesion', 'intraop_events',
    'cause_of_death',
  ];

  static bool _has(CaseRecord r, List<String> words) {
    if (words.isEmpty) return true;
    final text = [r.name, r.mrn, r.procedure, r.surgeryDate, for (final k in _searched) r.data[k]].where(filled).join(' ').toLowerCase();
    return words.every(text.contains);
  }

  /// "Search anything": an action whose word is being typed.
  List<HomeAction> get actions {
    final w = query.toLowerCase().trim();
    if (w.length < 2) return const [];
    return [
      for (final a in HomeAction.values)
        if (a.words.any((k) => k.startsWith(w) || w.startsWith(k))) a,
    ];
  }

  Future<void> undoDelete(CaseRecord record) async {
    await _patients.restore(record, _person);
    await load();
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _wait?.cancel();
    _patients.changes.removeListener(_changed);
    super.dispose();
  }
}
