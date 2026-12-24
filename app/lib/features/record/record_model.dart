import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../calc/scores.dart' as calc;
import '../../data/checks.dart';
import '../../data/icu.dart';
import '../../domain/domain.dart';
import '../../fields.dart';
import '../icu/icu_model.dart';

enum SaveState { idle, pending, saving, saved, failed }

/// How far a section is. [filled] of [total] boxes, [toCheck] of them read by a machine and not confirmed yet.
class SectionProgress {
  const SectionProgress(this.filled, this.total, this.toCheck);
  final int filled, total, toCheck;
  bool get started => filled > 0;
  bool get complete => total > 0 && filled == total && toCheck == 0;
  double get part => total == 0 ? 0 : filled / total;
}

/// One open record: every change is kept here, saved by itself shortly after, and can be undone.
class RecordModel extends ChangeNotifier {
  RecordModel(CaseRecord record, this.person, this._patients, {this.onLost}) : record = record.copy() {
    icu = IcuModel(data: () => this.record.data, write: (v) => set('_icu', v));
  }

  final Person person;
  final PatientRepository _patients;

  /// The last change could not be saved and the record is already closed. Gets the patient's name.
  final void Function(String name)? onLost;

  CaseRecord record;
  late final IcuModel icu;

  static const _typingPause = Duration(milliseconds: 600), _tapPause = Duration(milliseconds: 300);

  SaveState save = SaveState.idle;

  /// Goes up when values changed from outside the boxes on screen (undo, import, ICU), so the boxes take them over.
  int outside = 0;

  final _undo = <(Map<String, Object?>, Set<String>)>[];
  final _changed = <String>{};
  String? _lastKey;
  DateTime _lastPush = DateTime(2000);
  Timer? _timer;
  bool _closed = false, _deleted = false;

  bool get canUndo => _undo.isNotEmpty;
  Map<String, Object?> get data => record.data;

  // ------------------------------------------------------------------ sections

  List<SectionDef> get sections => Fields.sections.where(record.applies).toList();

  SectionProgress progress(SectionDef s) {
    if (s.id == 'icu') return SectionProgress(icu.started ? 1 : 0, 1, _icuToCheck);
    final p = record.progress(s);
    return SectionProgress(p.filled, p.total, toCheck(s).length);
  }

  int get _icuToCheck {
    if (!record.unverified.contains('_icu')) return 0;
    final n = [for (final t in IcuTab.values) icu.toCheck(t)].fold(icu.arrivalToCheck ? 1 : 0, (a, b) => a + b);
    return n == 0 ? 1 : n;
  }

  /// Values of a section that a machine read and nobody confirmed yet.
  List<String> toCheck(SectionDef s) => [for (final f in s.fields) if (record.unverified.contains(f.k)) f.k];

  int get toCheckCount => sections.fold(0, (n, s) => n + progress(s).toCheck);

  /// Where to go on: values to check first, then the first section less than half filled, then the first with a gap.
  SectionDef? get next {
    final all = [for (final s in sections) (s, progress(s))];
    return (all.where((e) => e.$2.toCheck > 0).firstOrNull ??
            all.where((e) => e.$2.part < .5).firstOrNull ??
            all.where((e) => !e.$2.complete).firstOrNull)
        ?.$1;
  }

  SectionDef? after(SectionDef s) {
    final all = sections, i = all.indexWhere((x) => x.id == s.id);
    return i < 0 || i + 1 >= all.length ? null : all[i + 1];
  }

  /// "Too low", "longer than the bypass time": a value to look at again. Never blocks.
  String? warning(String key) => fieldWarning(key, data);

  /// What the EuroSCORE still needs.
  List<String> get missingForEuroScore => [for (final k in const ['age', 'sex', 'urgency', 'intervention_weight']) if (!filled(data[k])) k];

  // ------------------------------------------------------------------ changing

  /// Typing in one box counts as one step for Undo.
  void _remember(String? key) {
    final now = DateTime.now();
    if (key == null || key != _lastKey || now.difference(_lastPush) > const Duration(seconds: 2)) {
      _undo.add((jsonDecode(jsonEncode(record.data)) as Map<String, Object?>, {...record.unverified}));
      if (_undo.length > 40) _undo.removeAt(0);
    }
    _lastKey = key;
    _lastPush = now;
  }

  void _put(String key, Object? value) {
    if (value == null || (value is String && value.trim().isEmpty) || (value is List && value.isEmpty)) {
      record.data.remove(key);
    } else {
      record.data[key] = value;
    }
    record.unverified.remove(key);
    _changed.add(key);
  }

  void set(String key, Object? value) {
    _remember(key);
    _put(key, value);
    calc.recalc(record.data);
    if (key == '_icu') {
      // Still "to check" while a row read from the flow sheet is not confirmed.
      if (icuHasUnchecked(record.data)) record.unverified.add('_icu');
      outside++;
    }
    _saveSoon(_typingPause);
  }

  /// Several values as one step.
  void setAll(Map<String, Object?> values) {
    _remember(null);
    values.forEach(_put);
    calc.recalc(record.data);
    outside++;
    _saveSoon(_tapPause);
  }

  void confirm(Iterable<String> keys) {
    final waiting = keys.where(record.unverified.contains).toList();
    if (waiting.isEmpty) return;
    _remember(null);
    record.unverified.removeAll(waiting);
    _changed.add('confirmed ${waiting.join(', ')}');
    _saveSoon(_tapPause);
  }

  void undo() {
    if (_undo.isEmpty) return;
    final (before, unverified) = _undo.removeLast();
    record
      ..data = before
      ..unverified = unverified;
    _lastKey = null;
    _changed.add('undo');
    outside++;
    _saveSoon(_tapPause);
  }

  /// The record as an import has just saved it.
  void replace(CaseRecord saved) {
    _remember(null);
    record = saved.copy();
    _lastKey = null;
    outside++;
    notifyListeners();
  }

  // ------------------------------------------------------------------ saving

  void _saveSoon(Duration wait) {
    save = SaveState.pending;
    _timer?.cancel();
    _timer = Timer(wait, _save);
    notifyListeners();
  }

  /// Saves what is still waiting. Before another screen opens on this record, and for "Try again".
  Future<void> flush() async {
    if ((_timer?.isActive ?? false) || save == SaveState.failed) {
      _timer?.cancel();
      await _save();
    }
  }

  Future<void> _save() async {
    final changed = {..._changed};
    _changed.clear();
    _show(SaveState.saving);
    try {
      await _patients.save(record, person, changed: changed);
      // A newer change may be waiting for its own turn by now.
      if (save == SaveState.saving) _show(SaveState.saved);
    } catch (e) {
      debugPrint('Record: could not save: $e');
      _changed.addAll(changed);
      _show(SaveState.failed);
      if (_closed) await _saveOnce();
    }
  }

  void _show(SaveState s) {
    save = s;
    if (!_closed) notifyListeners();
  }

  Future<void> _saveOnce() async {
    try {
      await _patients.save(record, person, changed: _changed);
    } catch (e) {
      debugPrint('Record: could not save on closing: $e');
      onLost?.call(record.name.isEmpty ? 'this record' : record.name);
    }
  }

  Future<void> delete() async {
    _timer?.cancel();
    await _patients.delete(record, person);
    _deleted = true; // saving on closing would bring it back
  }

  @override
  void dispose() {
    final waiting = (_timer?.isActive ?? false) || save == SaveState.failed;
    _timer?.cancel();
    _closed = true;
    if (waiting && !_deleted) unawaited(_saveOnce());
    icu.dispose();
    super.dispose();
  }
}
