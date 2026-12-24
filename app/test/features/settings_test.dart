import 'dart:typed_data';

import 'package:cardioreg/app/services.dart';
import 'package:cardioreg/data/auto_backup.dart';
import 'package:cardioreg/data/backup_codec.dart';
import 'package:cardioreg/domain/domain.dart';
import 'package:cardioreg/features/backup/backup_model.dart';
import 'package:cardioreg/features/backup/backup_pages.dart';
import 'package:cardioreg/features/settings/audit_line.dart';
import 'package:cardioreg/features/settings/help_texts.dart';
import 'package:cardioreg/features/settings/safety_pages.dart';
import 'package:cardioreg/features/settings/settings_model.dart';
import 'package:cardioreg/features/settings/settings_screen.dart';
import 'package:cardioreg/fields.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../data/records.dart';
import 'screen_test_kit.dart';

const _boss = Person('b', 'Dr. Test Consultant', Roles.consultant);
const _clerk = Person('c', 'Test Clerk', Roles.entry);
const _password = 'paper password';

class _Team extends Fake implements TeamRepository {
  final list = [_boss, const Person('r', 'Dr. Test Registrar', Roles.registrar), _clerk];
  @override
  Future<List<Person>> people() async => [...list];
  @override
  Future<Person> add(String name, String role, String pin, Person? by) async {
    final p = Person('n${list.length}', name, role);
    list.add(p);
    return p;
  }

  @override
  Future<void> remove(Person person, Person by) async => list.removeWhere((p) => p.id == person.id);
}

class _Patients extends TestPatients {
  _Patients(super.records);
  final bin = <CaseRecord>[];
  @override
  Future<List<CaseRecord>> deleted(Person viewer) async => [...bin];
  @override
  Future<int> count() async => records.length;
  @override
  Future<void> restore(CaseRecord record, Person by) async {
    if (broken) throw StateError('disk');
    bin.remove(record);
    records.add(record);
  }

  @override
  Future<void> deleteForever(CaseRecord record, Person by) async => bin.remove(record);
}

class _Audit extends TestAudit {
  List<Map<String, Object?>> rows = [];
  @override
  Future<List<Map<String, Object?>>> recent({int limit = 200}) async => broken ? throw StateError('disk') : rows;
}

class _Backups implements BackupRepository {
  int missing = 2, merged = 0;
  @override
  Future<Map<String, Object?>> snapshot() async => {
        'app': 'CardioReg',
        'version': 1,
        'created_at': '2026-12-20T09:00:00.000Z',
        'cases': [{'id': 'a'}, {'id': 'b'}, {'id': 'c'}],
      };
  @override
  Future<int> wouldRestore(Map<String, Object?> snapshot) async => missing;
  @override
  Future<(int, int)> merge(Map<String, Object?> snapshot, Person? by) async {
    merged++;
    return (missing, 0);
  }
}

class _Services extends TestServices {
  _Services(super.patients, this.team, this.backups, super.audit);
  @override
  final TeamRepository team;
  @override
  final BackupRepository backups;
}

void main() {
  const channel = MethodChannel('cardioreg/backupfile');
  late _Patients patients;
  late _Team team;
  late _Audit audit;
  late _Backups backups;
  late AutoBackup auto;

  /// What the pretend Android file screen gives back.
  String? chosen;
  Uint8List? inFile;
  var writes = 0;

  AppServices services() => _Services(patients, team, backups, audit);
  Future<String?> saved(String k) => const FlutterSecureStorage().read(key: k);

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    loadFields();
    await loadFonts();
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    chosen = 'content://drive/1';
    inFile = null;
    writes = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async => switch (call.method) {
          'choose' => chosen,
          'read' => inFile,
          'name' => 'CardioReg-auto-backup.crbackup',
          'write' => () {
              writes++;
              return null;
            }(),
          _ => null,
        });
    CaseRecord rec(String id, String mrn, String name) =>
        CaseRecord(id, cabg(mrn: mrn, name: name), {}, '2026-12-20T09:00:00.000Z', '2026-12-20T09:00:00.000Z', _boss.name, _boss.name);
    patients = _Patients([rec('1', '10398', 'Test One'), rec('2', '10355', 'Test Two')])..bin.addAll([rec('3', '10266', 'Test Gone'), rec('4', '10381', '')]);
    team = _Team();
    backups = _Backups();
    String at(int hoursAgo) => DateTime.now().subtract(Duration(hours: hoursAgo)).toUtc().toIso8601String();
    audit = _Audit()
      ..rows = [
        {'at': at(0), 'person': _boss.name, 'action': 'edit', 'case_id': '2', 'detail': 'age, sex, mrn'},
        {'at': at(0), 'person': _boss.name, 'action': 'unlock', 'case_id': null, 'detail': 'fingerprint'},
        {'at': at(30), 'person': 'Test Clerk', 'action': 'create', 'case_id': '1', 'detail': '10398'},
        {'at': at(72), 'person': 'Test Clerk', 'action': 'delete', 'case_id': '3', 'detail': '10266'},
        {'at': at(72), 'person': 'Test Clerk', 'action': 'export', 'case_id': null, 'detail': 'Case log · names hidden'},
      ];
    auto = AutoBackup();
    await auto.init(backups);
    await AutoBackup.i.init(backups);
  });
  tearDown(() => auto.dispose());

  BackupModel backup([Person? by = _boss]) {
    final m = BackupModel(backups, audit, by, auto: auto, saveFile: (name, bytes) async => name);
    addTearDown(m.dispose);
    return m;
  }

  group('backup', () {
    test('turning it on needs a password typed twice, then one place', () async {
      final m = backup();
      await m.load();
      expect(m.hasPassword, isFalse);
      expect(await m.turnOn(first: 'short', again: 'short'), isFalse);
      expect(m.error, contains('at least 8'));
      expect(await m.turnOn(first: _password, again: 'something else'), isFalse);
      expect([m.error, await saved('backup_password')], ['The two passwords are not the same.', null]);
      expect(await m.turnOn(first: _password, again: _password), isTrue);
      expect([auto.on, writes, await saved('backup_password')], [true, 1, _password]);
      expect(audit.lines.single, startsWith('automatic backup on'));
    });

    test('leaving the file screen changes nothing', () async {
      chosen = null;
      final m = backup();
      expect(await m.turnOn(first: _password, again: _password), isFalse);
      expect([m.error, auto.on, m.busy, await saved('backup_password')], [null, false, null, null]);
    });

    test('a file made with another password is opened with that password, and only then', () async {
      await const FlutterSecureStorage().write(key: 'backup_password', value: 'the newer one');
      inFile = await BackupCodec.encode(await backups.snapshot(), _password);
      final m = backup();
      await m.pickFile();
      expect([m.file!.name, m.contents, m.error], ['CardioReg-auto-backup.crbackup', null, null]);
      expect(await m.openFile('wrong password'), isFalse);
      expect([m.error, m.file == null], ['Wrong backup password, or the file is damaged.', false]);
      expect(await m.openFile(_password), isTrue);
      expect([m.contents!.records, m.contents!.missing, m.contents!.made!.toUtc().day], [3, 2, 20]);
      expect(await m.bringBack(), (2, 0));
      // An old copy must not change the password of the automatic backup.
      expect(await saved('backup_password'), 'the newer one');
      expect(await m.useFile(), isTrue);
      expect([await saved('backup_password'), auto.on], [_password, true]);
    });

    test('the saved password opens the file at once', () async {
      await const FlutterSecureStorage().write(key: 'backup_password', value: _password);
      inFile = await BackupCodec.encode(await backups.snapshot(), _password);
      final m = backup();
      await m.pickFile();
      expect(m.contents!.records, 3);
    });

    test('on a new device the file brings its password along', () async {
      inFile = await BackupCodec.encode(await backups.snapshot(), _password);
      final m = backup(null);
      await m.pickFile();
      await m.openFile(_password);
      await m.bringBack();
      expect(await saved('backup_password'), _password);
    });

    test('another kind of file says so', () async {
      inFile = Uint8List.fromList(List.filled(200, 7));
      final m = backup();
      await m.pickFile();
      expect(await m.openFile(_password), isFalse);
      expect(m.error, 'This is not a CardioReg backup file.');
    });

    test('only a consultant manages it', () => expect([backup().canManage, backup(_clerk).canManage, backup(null).canManage], [true, false, true]));
  });

  group('settings', () {
    SettingsModel settings([Person p = _boss]) {
      final m = SettingsModel(patients, team, audit, p);
      addTearDown(m.dispose);
      return m;
    }

    test('a restored record leaves the list; a failure leaves it there', () async {
      final m = settings();
      await m.load();
      expect([m.deleted.length, m.records, m.team.length], [2, 2, 3]);
      patients.broken = true;
      expect(await m.restore(m.deleted.first), isFalse);
      expect(m.deleted, hasLength(2));
      patients.broken = false;
      expect(await m.restore(m.deleted.first), isTrue);
      expect([m.deleted.length, m.records], [1, 3]);
      expect(await m.deleteForever(m.deleted.first), isTrue);
      expect(m.deleted, isEmpty);
    });

    test('the unit name, drug strengths and screenshots are kept under their old names', () async {
      final m = settings();
      await m.load();
      expect(await m.setUnit('  Test Unit '), isTrue);
      expect(await m.setStrength('adr', 6), isTrue);
      await m.setScreenshots(false);
      expect([await saved('unit_name'), await saved('allow_screenshots')], ['Test Unit', '0']);
      final again = settings();
      await again.load();
      expect([again.unit, again.strengths['adr'], again.strengths['norad'], again.screenshots], ['Test Unit', 6, 8, false]);
    });

    test('the audit log in plain words, with filters', () async {
      final m = settings();
      await m.load();
      expect(await m.loadAudit(), isTrue);
      expect([for (final l in m.auditShown) l.text], [
        '${Fields.byKey['age'] == null ? 'Changed' : 'Changed ${Fields.byKey['age']!.label}'} and 2 more · MR 10355',
        'Unlocked with a fingerprint',
        'Added a patient · MR 10398',
        'Deleted a record · MR 10266',
        'Exported data · Case log · names hidden',
      ]);
      m.showAudit(AuditKind.deleted);
      expect(m.auditShown.single.text, 'Deleted a record · MR 10266');
      audit.broken = true;
      expect(await m.loadAudit(), isFalse);
    });

    test('help is found by any word', () {
      expect(findGuides('google drive').map((g) => g.title), ['Keep data safe']);
      expect(findGuides(''), hasLength(guides.length));
      expect(findGuides('zzz'), isEmpty);
    });
  });

  for (final (name, size, text) in devices) {
    group(name, () {
      Future<void> tap(WidgetTester t, Finder f) async {
        await t.ensureVisible(f.first);
        await t.pumpAndSettle();
        await t.tap(f.first);
        await t.pumpAndSettle();
      }

      testWidgets('every topic', (t) async {
        await openScreen(t, services(), Scaffold(body: SafeArea(child: SettingsScreen(person: _boss))), size: size, text: text);
        await shot(t, '$name-settings');
        final phone = name != 'tablet';
        for (final x in ['Backup and restore', 'Recently deleted', 'Claude Reader setup', 'Team', 'Security and audit log', 'ICU drugs', if (phone) 'Display', 'Help', 'Storage and about']) {
          await tap(t, find.text(x));
          await shot(t, '$name-$x');
          if (x == 'Help') {
            await tap(t, find.text('Add a patient'));
            await shot(t, '$name-guide');
            await tap(t, find.byTooltip('Back').last);
          }
          if (phone) await tap(t, find.byTooltip('Back').last);
        }
      });

      testWidgets('turn on backup', (t) async {
        await openScreen(t, services(), const TurnOnBackupPage(by: _boss), size: size, text: text);
        await t.tap(find.text('Choose where to save'));
        await shot(t, '$name-turn-on');
        expect(find.text('Use at least 8 characters.'), findsOneWidget);
      });

      testWidgets('add a person', (t) async {
        await openScreen(t, services(), Scaffold(body: SettingsScreen(person: _boss)), size: size, text: text);
        await t.scrollUntilVisible(find.text('Team'), 200, scrollable: find.byType(Scrollable).first);
        await tap(t, find.text('Team'));
        await tap(t, find.text('Add person'));
        await t.enterText(find.byType(TextField), 'Dr. New Person');
        await shot(t, '$name-add-person');
        await tap(t, find.text('Data entry'));
        await tap(t, find.text('Next: their PIN'));
        await shot(t, '$name-their-pin');
        for (var round = 0; round < 2; round++) {
          for (final d in '135790'.split('')) {
            await tap(t, find.text(d));
          }
        }
        await t.pump(const Duration(milliseconds: 100));
        await t.pumpAndSettle();
        expect(team.list.last.name, 'Dr. New Person');
        expect(team.list.last.role, Roles.entry);
        expect(find.text('Dr. New Person'), findsOneWidget);
      });

      testWidgets('audit log', (t) async {
        final m = SettingsModel(patients, team, audit, _boss);
        addTearDown(m.dispose);
        await openScreen(t, services(), AuditPage(model: m), size: size, text: text);
        await shot(t, '$name-audit');
        await tap(t, find.text('Exports'));
        expect(find.textContaining('Exported data'), findsOneWidget);
        expect(find.textContaining('Added a patient'), findsNothing);
      });

      testWidgets('restore', (t) async {
        inFile = await t.runAsync(() async => BackupCodec.encode(await backups.snapshot(), _password));
        await openScreen(t, services(), const RestorePage(by: _boss), size: size, text: text);
        Future<void> real(String button) async {
          await t.tap(find.text(button));
          for (var i = 0; i < 100 && (i < 3 || find.byType(FilledButton).evaluate().isEmpty || (t.widget(find.byType(FilledButton).last) as FilledButton).onPressed == null && i < 40); i++) {
            await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
            await t.pump(const Duration(milliseconds: 50));
          }
          await t.pumpAndSettle();
        }

        await real('Choose the backup file');
        await t.enterText(find.byType(TextField), _password);
        await shot(t, '$name-restore');
        await real('Open backup');
        expect(find.text('3 records'), findsOneWidget);
        await shot(t, '$name-restore-found');
        await real('Bring back 2 records');
        expect(find.text('Keep backing up to this file?'), findsOneWidget);
        await t.tap(find.text('Not now'));
        await t.pumpAndSettle();
        expect(backups.merged, 1);
      });
    });
  }
}
