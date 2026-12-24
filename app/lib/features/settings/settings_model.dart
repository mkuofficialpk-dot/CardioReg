import 'package:flutter/foundation.dart';

import '../../data/biometric.dart';
import '../../data/icu.dart';
import '../../data/prefs.dart';
import '../../data/secure_window.dart';
import '../../data/unit_strengths.dart';
import '../../domain/domain.dart';
import 'audit_line.dart';

/// Everything behind Settings, except backup and the AIs, which have their own.
class SettingsModel extends ChangeNotifier {
  SettingsModel(this._patients, this._team, this._audit, this.person, {Future<List<String>> Function()? aiNames}) : _aiNames = aiNames;
  final PatientRepository _patients;
  final TeamRepository _team;
  final AuditLog _audit;
  final Person person;
  final Future<List<String>> Function()? _aiNames;

  bool loaded = false;

  /// Something could not be read. What was read before stays on the screen.
  bool failed = false;
  bool _closed = false;

  List<Person> team = const [];
  List<CaseRecord> deleted = const [];

  /// All records on this device, whoever may see them.
  int records = 0;
  String unit = '';
  bool screenshots = false, hasFingerprint = false, fingerprint = false;
  Map<String, double> strengths = defaultStrengths();

  /// The AIs that are added; empty when none, null when unknown.
  List<String>? aiNames;

  List<AuditLine>? audit;
  AuditKind auditKind = AuditKind.all;
  List<AuditLine> get auditShown => [for (final l in audit ?? const <AuditLine>[]) if (auditKind == AuditKind.all || l.kind == auditKind) l];

  bool get canManage => person.canManageTeam;

  Future<void> load() async {
    failed = false;
    try {
      team = await _team.people();
      records = await _patients.count();
      deleted = await _patients.deleted(person);
      unit = await Prefs.get('unit_name') ?? '';
      screenshots = await Prefs.allowScreenshots();
      strengths = await unitStrengths();
      hasFingerprint = await Biometric.available();
      fingerprint = await Biometric.enabledFor(person);
      loaded = true;
    } catch (e) {
      debugPrint('Settings: ${e.runtimeType}');
      failed = true;
    }
    _tell();
    await loadAi();
  }

  Future<void> loadAi() async {
    try {
      aiNames = await _aiNames?.call();
    } catch (_) {
      aiNames = null;
    }
    _tell();
  }

  // ------------------------------------------------------------------ recently deleted

  Future<bool> restore(CaseRecord r) => _try(() async {
        await _patients.restore(r, person);
        deleted = await _patients.deleted(person);
        records = await _patients.count();
      });

  Future<bool> deleteForever(CaseRecord r) => _try(() async {
        await _patients.deleteForever(r, person);
        deleted = await _patients.deleted(person);
      });

  // ------------------------------------------------------------------ team

  /// After someone was added.
  Future<bool> loadTeam() => _try(() async => team = await _team.people());

  Future<bool> removePerson(Person p) => _try(() async {
        await _team.remove(p, person);
        team = await _team.people();
      });

  // ------------------------------------------------------------------ security

  /// False when the fingerprint was not recognised; nothing changes then.
  Future<bool> setFingerprint(bool on) async {
    if (on && !await Biometric.verify('Confirm your fingerprint to turn on fingerprint unlock')) return false;
    return _try(() async {
      await Biometric.setEnabled(person, on);
      await _audit.add(person, on ? 'fingerprint on' : 'fingerprint off');
      fingerprint = on;
    });
  }

  Future<bool> setScreenshots(bool allowed) => _try(() async {
        await Prefs.set('allow_screenshots', allowed ? '1' : '0');
        await SecureWindow.apply(allowScreenshots: allowed);
        await _audit.add(person, allowed ? 'screenshots allowed' : 'screenshots blocked');
        screenshots = allowed;
      });

  static const auditLines = 500;

  Future<bool> loadAudit() => _try(() async {
        final rows = await _audit.recent(limit: auditLines);
        // Lines name the MR number only for records this person may open.
        final mrns = {for (final r in [...await _patients.all(person), ...deleted]) r.id: r.mrn};
        audit = [for (final r in rows) AuditLine(r, mrn: mrns[r['case_id']])];
      });

  void showAudit(AuditKind kind) {
    auditKind = kind;
    _tell();
  }

  // ------------------------------------------------------------------ this device

  Future<bool> setUnit(String name) => _try(() async {
        final text = name.trim();
        await Prefs.set('unit_name', text.isEmpty ? null : text);
        unit = text;
      });

  Future<bool> setStrength(String drug, double strength) => _try(() async {
        final next = {...strengths, drug: strength};
        await saveUnitStrengths(next);
        strengths = next;
      });

  Future<bool> showExploreTipAgain() => _try(() => Prefs.set('explore_tip_seen', null));

  Future<bool> _try(Future<void> Function() job) async {
    var ok = true;
    try {
      await job();
    } catch (e) {
      debugPrint('Settings: ${e.runtimeType}');
      ok = false;
    }
    _tell();
    return ok;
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

/// "4 mg"
String strengthText(IcuDrug d, double v) => '${v == v.roundToDouble() ? v.toInt() : v} ${d.strengthUnit}';

/// What a role lets someone do, in a few words.
({String name, String can}) roleWords(String role) => switch (role) {
      Roles.consultant => (name: 'Consultant', can: 'Everything, including the team'),
      Roles.registrar => (name: 'Registrar', can: 'Own cases: adds, edits and deletes'),
      Roles.entry => (name: 'Data entry', can: 'Adds and edits, cannot delete'),
      _ => (name: role, can: ''),
    };
