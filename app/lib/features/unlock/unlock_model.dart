import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/biometric.dart';
import '../../data/prefs.dart';
import '../../domain/domain.dart';

const pinLength = 6;

/// Who opens the app, and with which PIN or fingerprint.
class UnlockModel extends ChangeNotifier {
  UnlockModel(this._team, this._audit, {required this.onUnlocked});
  final TeamRepository _team;
  final AuditLog _audit;
  final ValueChanged<Person> onUnlocked;

  /// Wrong PINs in a row before the first pause.
  static const triesBeforePause = 5;

  /// The last person comes first. Null while loading; empty on a new device, which needs a first person.
  List<Person>? people;

  /// The list of people could not be read.
  bool failed = false;
  Person? who;
  String pin = '';
  String? error;

  /// The chosen person may use the fingerprint.
  bool fingerprint = false;

  int _wrong = 0;
  DateTime? _pausedUntil;
  bool _checking = false, _asked = false, _closed = false;
  Timer? _tick;

  int get wrongPins => _wrong;
  bool get paused => _pausedUntil != null && DateTime.now().isBefore(_pausedUntil!);

  /// "0:28", rounded up so that the last second shows 0:01.
  String get timeLeft {
    final secs = (_pausedUntil!.difference(DateTime.now()).inMilliseconds / 1000).ceil().clamp(0, 3600);
    return '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
  }

  Future<void> load() async {
    failed = false;
    try {
      final all = await _team.people();
      _wrong = int.tryParse(await Prefs.get('pin_fails') ?? '') ?? 0;
      _pausedUntil = DateTime.tryParse(await Prefs.get('pin_wait') ?? '');
      final last = await Prefs.get('last_person');
      people = [...all.where((p) => p.id == last), ...all.where((p) => p.id != last)];
      who = people!.firstOrNull;
    } catch (_) {
      failed = true;
    }
    _tell();
    if (paused) _countDown();
    await _checkFingerprint(askNow: true);
  }

  Future<void> choose(Person p) async {
    who = p;
    pin = '';
    error = null;
    fingerprint = false;
    _tell();
    await _checkFingerprint();
  }

  Future<void> _checkFingerprint({bool askNow = false}) async {
    final p = who;
    if (p == null) return;
    final on = await Biometric.enabledFor(p) && await Biometric.available();
    if (_closed || who != p) return;
    fingerprint = on;
    _tell();
    if (!on || !askNow || _asked || paused) return;
    _asked = true;
    await useFingerprint();
  }

  Future<void> useFingerprint() async {
    final p = who!;
    if (paused || !await Biometric.verify('Unlock CardioReg as ${p.name}')) return;
    if (!_closed) await _open(p, 'fingerprint');
  }

  Future<void> _open(Person p, String how) async {
    await Prefs.set('pin_fails', null);
    await Prefs.set('pin_wait', null);
    await Prefs.set('last_person', p.id);
    await _audit.add(p, 'unlock', detail: how);
    onUnlocked(p);
  }

  void delete() {
    if (_checking || pin.isEmpty) return;
    pin = pin.substring(0, pin.length - 1);
    _tell();
  }

  Future<void> type(String digit) async {
    final p = who;
    if (p == null || _checking || paused || pin.length >= pinLength) return;
    pin += digit;
    error = null;
    _tell();
    if (pin.length < pinLength) return;
    _checking = true;
    try {
      if (await _team.checkPin(p, pin)) {
        await _open(p, 'PIN');
        return;
      }
      await _wrongPin(p);
    } catch (_) {
      error = 'The PIN could not be checked. Try again.';
    } finally {
      _checking = false;
      pin = '';
      _tell();
    }
  }

  /// The count survives closing the app. From the 5th wrong PIN the pause doubles each time, up to 1 hour.
  Future<void> _wrongPin(Person p) async {
    _wrong++;
    await Prefs.set('pin_fails', '$_wrong');
    final left = triesBeforePause - _wrong;
    if (left > 0) {
      error = 'Wrong PIN. $left ${left == 1 ? 'try' : 'tries'} left before a pause.';
      return;
    }
    final secs = (30 * (1 << (-left).clamp(0, 7))).clamp(30, 3600);
    _pausedUntil = DateTime.now().add(Duration(seconds: secs));
    await Prefs.set('pin_wait', _pausedUntil!.toIso8601String());
    _countDown();
    await _audit.add(p, 'wrong PIN', detail: '$_wrong in a row');
  }

  void _countDown() {
    _tick?.cancel();
    if (_closed) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!paused) t.cancel();
      _tell();
    });
  }

  void _tell() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _tick?.cancel();
    super.dispose();
  }
}

/// A new person and their PIN, typed twice. On a new device it is the first person, always a consultant; later a
/// consultant ([by]) adds others, whose name and role are given already.
class SetUpModel extends ChangeNotifier {
  SetUpModel(this._team, {required this.onDone, String? name, this.role = Roles.consultant, this.by})
      : _name = name ?? '',
        named = name != null;
  final TeamRepository _team;
  final VoidCallback onDone;
  final String role;
  final Person? by;

  String _name, pin = '', _first = '';
  String? error;

  /// The name is given; the PIN comes next.
  bool named;
  bool _saving = false, _closed = false;

  bool get canContinue => _name.trim().isNotEmpty;
  bool get again => _first.isNotEmpty;

  void typeName(String text) {
    _name = text;
    _tell();
  }

  void next() {
    if (!canContinue) return;
    named = true;
    _tell();
  }

  /// One step back: from the second PIN to the first, then to the name.
  void back() {
    if (_saving) return;
    named = again;
    _first = pin = '';
    error = null;
    _tell();
  }

  void delete() {
    if (_saving || pin.isEmpty) return;
    pin = pin.substring(0, pin.length - 1);
    _tell();
  }

  Future<void> type(String digit) async {
    if (_saving || pin.length >= pinLength) return;
    pin += digit;
    error = null;
    _tell();
    if (pin.length < pinLength) return;
    if (!again) {
      _first = pin;
      pin = '';
      _tell();
      return;
    }
    if (pin != _first) {
      error = 'The PINs are not the same. Choose again.';
    } else {
      _saving = true;
      try {
        await _team.add(_name.trim(), role, pin, by);
        onDone();
        return;
      } catch (_) {
        error = 'This could not be saved. Choose the PIN again.';
      } finally {
        _saving = false;
      }
    }
    _first = pin = '';
    _tell();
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
