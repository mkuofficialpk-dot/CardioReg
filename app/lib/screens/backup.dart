import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/auto_backup.dart';
import '../data/backup_codec.dart';
import '../domain/domain.dart';
import '../data/prefs.dart';
import '../app/services.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Backup and restore. A backup is one encrypted file the user saves to Google Drive (or anywhere) with the
/// Android "Save to" screen. It opens only with the backup password.
class Backup {
  static String _fileName() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return 'CardioReg-backup-${n.year}-${two(n.month)}-${two(n.day)}-${two(n.hour)}${two(n.minute)}.crbackup';
  }

  static Future<T> _busy<T>(BuildContext context, String msg, Future<T> Function() job) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(width: 18),
            Expanded(child: Text(msg, style: const TextStyle(fontSize: 16))),
          ]),
        ),
      ),
    );
    try {
      return await job();
    } finally {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  /// Returns true when a backup file was saved.
  static Future<bool> backupNow(BuildContext context, Person by) async {
    final app = context.services;
    var pw = await Prefs.backupPassword();
    if (pw == null) {
      if (!context.mounted) return false;
      pw = await setPassword(context);
      if (pw == null) return false;
    }
    if (!context.mounted) return false;
    final password = pw;
    final bytes = await _busy(context, 'Encrypting backup…', () async {
      return BackupCodec.encode(await app.backups.snapshot(), password);
    });
    if (!context.mounted) return false;
    String? path;
    try {
      path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save CardioReg backup',
        fileName: _fileName(),
        bytes: bytes,
      );
    } catch (e) {
      if (context.mounted) toast(context, 'Could not save the backup: $e');
      return false;
    }
    if (!context.mounted) return false;
    if (path == null) {
      toast(context, 'Backup not saved. Nothing was changed.');
      return false;
    }
    await Prefs.set('last_backup', DateTime.now().toIso8601String());
    await app.audit.add(by, 'backup', detail: '${(bytes.length / 1024).toStringAsFixed(0)} KB');
    if (context.mounted) toast(context, 'Backup saved. Keep the backup password safe — the file opens only with it.');
    return true;
  }

  /// Turns on automatic backup. Either links the backup file already in Drive (after a reinstall or on a new
  /// tablet) or makes a new one. An existing file is checked first, so an empty tablet never overwrites a good backup.
  static Future<bool> setupAuto(BuildContext context, Person by) async {
    if (!by.canManageTeam && await Prefs.backupPassword() == null) {
      if (context.mounted) toast(context, 'Ask the consultant to turn on automatic backup.');
      return false;
    }
    if (!context.mounted) return false;
    final mode = await showDialog<String>(context: context, builder: (_) => const _ChooseMode());
    if (mode == null || !context.mounted) return false;
    if (mode == 'existing') return _linkExisting(context, by);

    if (await Prefs.backupPassword() == null) {
      if (!context.mounted) return false;
      final pw = await setPassword(context);
      if (pw == null) return false;
    }
    if (!context.mounted) return false;
    final go = await confirm(
      context,
      'Create the backup file',
      'On the next screen, tap ☰ and choose Google Drive, then Save.\n\n'
          'You do this only once. After that CardioReg updates the same file by itself whenever records change.',
      'Choose location',
    );
    if (!go) return false;
    final uri = await AutoBackup.i.choose();
    if (uri == null || !context.mounted) return false;
    return _enable(context, by, uri);
  }

  static Future<bool> _enable(BuildContext context, Person by, String uri) async {
    final app = context.services;
    final ok = await _busy(context, 'Saving backup…', () => AutoBackup.i.enable(uri));
    if (context.mounted) toast(context, ok ? 'Automatic backup is on.' : (AutoBackup.i.error ?? 'Backup failed.'));
    if (ok) await app.audit.add(by, 'automatic backup on', detail: AutoBackup.i.name);
    return ok;
  }

  /// Opens a backup file with the password (asking for it if needed). Returns null if cancelled.
  static Future<Map<String, Object?>?> _open(BuildContext context, List<int> bytes) async {
    var pw = await Prefs.backupPassword();
    var first = true;
    while (true) {
      if (!context.mounted) return null;
      if (pw == null || !first) {
        pw = await showDialog<String>(context: context, builder: (_) => _AskPassword(initial: first ? pw : null));
        if (pw == null || !context.mounted) return null;
      }
      first = false;
      final tryPw = pw;
      try {
        final snap = await _busy(context, 'Opening backup…', () => BackupCodec.decode(bytes, tryPw));
        if (await Prefs.backupPassword() != tryPw) await Prefs.set('backup_password', tryPw);
        return snap;
      } on BackupError catch (e) {
        if (context.mounted) toast(context, e.message);
      }
    }
  }

  /// Picks an existing backup file, brings back anything missing from it, then keeps writing to that same file.
  static Future<bool> _linkExisting(BuildContext context, Person by) async {
    final app = context.services;
    final uri = await AutoBackup.i.choose(existing: true);
    if (uri == null || !context.mounted) return false;
    final bytes = await _busy(context, 'Reading file…', () => AutoBackup.i.read(uri));
    if (bytes == null || !context.mounted) return false;
    final snap = await _open(context, bytes);
    if (snap == null || !context.mounted) return false;
    final missing = await app.backups.wouldRestore(snap);
    if (missing > 0) {
      if (!context.mounted) return false;
      final ok = await confirm(
        context,
        'Bring back $missing ${missing == 1 ? 'record' : 'records'} first?',
        'This backup has $missing ${missing == 1 ? 'record that is' : 'records that are'} not on this tablet (or newer than here). '
            'They will be added before automatic backup starts, so nothing in the file is lost.',
        'Bring back and continue',
      );
      if (!ok || !context.mounted) return false;
      await _busy(context, 'Restoring…', () => app.backups.merge(snap, by));
    }
    if (!context.mounted) return false;
    return _enable(context, by, uri);
  }

  /// Picks a backup file and adds what is missing. [by] is null on a new tablet (no one set up yet).
  /// Afterwards offers to keep backing up to that same file.
  static Future<bool> restore(BuildContext context, Person? by) async {
    final app = context.services;
    final uri = await AutoBackup.i.choose(existing: true);
    if (uri == null || !context.mounted) return false;
    final bytes = await _busy(context, 'Reading file…', () => AutoBackup.i.read(uri));
    if (bytes == null || !context.mounted) return false;
    final snap = await _open(context, bytes);
    if (snap == null || !context.mounted) return false;
    final n = await app.backups.wouldRestore(snap);
    final total = (snap['cases'] as List?)?.length ?? 0;
    final when = fmtDate(snap['created_at']?.toString().substring(0, 10));
    if (!context.mounted) return false;
    if (n == 0) {
      toast(context, 'Everything in this backup ($total records, $when) is already on this tablet.');
    } else {
      final ok = await confirm(
        context,
        'Bring back $n ${n == 1 ? 'record' : 'records'}?',
        'Backup from $when with $total records. $n of them are missing here or newer than here.\n\n'
            'Nothing on this tablet is deleted.',
        'Bring back',
      );
      if (!ok || !context.mounted) return false;
      final (cases, people) = await _busy(context, 'Restoring…', () => app.backups.merge(snap, by));
      if (context.mounted) toast(context, 'Brought back $cases records${people > 0 ? ' and $people team members' : ''}.');
    }
    // Keep using this same file for automatic backup (no second file).
    if (!AutoBackup.i.on && context.mounted) {
      final keep = await confirm(
        context,
        'Keep backing up to this file?',
        'CardioReg will update this same file automatically from now on.',
        'Yes, use this file',
      );
      if (keep && context.mounted) {
        final ok = await AutoBackup.i.enable(uri);
        if (context.mounted && !ok) toast(context, AutoBackup.i.error ?? 'Backup failed.');
      }
    }
    return true;
  }

  /// Asks for a new backup password (twice). Returns it, or null if cancelled.
  static Future<String?> setPassword(BuildContext context) async {
    final pw = await showDialog<String>(context: context, builder: (_) => const _PasswordDialog());
    if (pw != null) await Prefs.set('backup_password', pw);
    return pw;
  }

}

/// Settings › Backup & restore.
class BackupSection extends StatefulWidget {
  const BackupSection({super.key, required this.person});
  final Person person;
  @override
  State<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends State<BackupSection> with UsesServices {
  bool hasPw = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await Prefs.backupPassword();
    if (mounted) setState(() => hasPw = p != null);
  }

  @override
  Widget build(BuildContext context) {
    final boss = widget.person.canManageTeam;
    return ListenableBuilder(
      listenable: AutoBackup.i,
      builder: (context, _) {
        final a = AutoBackup.i;
        final ok = a.on && a.error == null;
        final (bg, fg, icon) = !a.on
            ? (C.amberChip, C.amberInk, Icons.cloud_off_outlined)
            : a.error != null
                ? (C.redSoft, C.red, Icons.error_outline)
                : (C.greenSoft, C.greenInk, Icons.cloud_done_outlined);
        final title = !a.on
            ? 'Automatic backup is off'
            : a.running
                ? 'Saving backup…'
                : a.error != null
                    ? 'Automatic backup needs attention'
                    : 'Automatic backup is on';
        final sub = !a.on
            ? 'Turn it on once. CardioReg then keeps one encrypted file in your Google Drive up to date by itself.'
            : a.error ?? 'Saves to ${a.name} · last saved ${a.last == null ? 'never' : backupAge(a.last!)}'
                '${a.dirty ? ' · new changes will be saved in a moment' : ''}';
        final status = Row(children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
            child: a.running
                ? const Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 3))
                : Icon(icon, color: fg),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(sub, style: TextStyle(fontSize: 14, color: a.error != null ? C.red : C.ink3, height: 1.35)),
            ]),
          ),
        ]);
        final actions = Wrap(spacing: 10, runSpacing: 10, children: [
          if (!a.on || a.error != null)
            FilledButton.icon(
              onPressed: () async {
                await Backup.setupAuto(context, widget.person);
                _load();
              },
              icon: const Icon(Icons.cloud_upload_outlined),
              label: Text(a.on ? 'Choose location again' : 'Turn on automatic backup'),
            ),
          if (ok)
            FilledButton.icon(
              onPressed: a.running ? null : () => a.run(force: true),
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Back up now'),
            ),
          if (a.on && boss)
            OutlinedButton(
              onPressed: () async {
                await Backup.setupAuto(context, widget.person);
                _load();
              },
              child: const Text('Change location'),
            ),
          if (a.on && boss)
            OutlinedButton(
              onPressed: () async {
                final yes = await confirm(context, 'Turn off automatic backup?',
                    'The backup file already saved stays where it is, but it will stop being updated.', 'Turn off',
                    danger: true);
                if (yes) {
                  await a.disable();
                  await app.audit.add(widget.person, 'automatic backup off');
                }
              },
              child: const Text('Turn off'),
            ),
        ]);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Backup & restore', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              status,
              const SizedBox(height: 16),
              actions,
            ]),
          ),
          const SizedBox(height: 16),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(children: [
              _row(
                'How it works',
                'One file, always up to date — like WhatsApp backup. After any change, CardioReg waits 20 seconds, '
                    'then encrypts everything and replaces the file. It also saves when you leave the app. '
                    'Google Drive keeps older versions of the file for 30 days.',
                null,
              ),
              _row(
                'Backup password',
                hasPw
                    ? 'Set. Write it down and keep it away from the tablet. It is needed to restore on a new tablet.'
                    : 'Not set yet. You will be asked for one when you turn on backup.',
                OutlinedButton(
                  onPressed: boss
                      ? () async {
                          await Backup.setPassword(context);
                          await AutoBackup.i.run(force: true);
                          _load();
                        }
                      : null,
                  child: Text(hasPw ? 'Change' : 'Set'),
                ),
              ),
              _row(
                'Save an extra copy',
                'A separate dated file, for example once a month or before changing tablets.',
                OutlinedButton(
                  onPressed: () async {
                    await Backup.backupNow(context, widget.person);
                    _load();
                  },
                  child: const Text('Save copy'),
                ),
              ),
              _row(
                'Restore from a backup',
                'Choose a backup file. Nothing on this tablet is deleted; newer versions of records replace older ones.',
                OutlinedButton(
                  onPressed: boss
                      ? () async {
                          await Backup.restore(context, widget.person);
                          _load();
                        }
                      : null,
                  child: const Text('Restore…'),
                ),
              ),
            ]),
          ),
        ]);
      },
    );
  }

  Widget _row(String a, String b, Widget? action) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.divider))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(b, style: const TextStyle(fontSize: 14, color: C.ink3, height: 1.4)),
            ]),
          ),
          if (action != null) ...[const SizedBox(width: 12), action],
        ]),
      );
}

String backupAge(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 2) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} minutes ago';
  if (d.inHours < 24) return '${d.inHours} ${d.inHours == 1 ? 'hour' : 'hours'} ago';
  return '${d.inDays} ${d.inDays == 1 ? 'day' : 'days'} ago';
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();
  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final a = TextEditingController();
  final b = TextEditingController();
  bool show = false;
  String? error;

  void _ok() {
    if (a.text.length < 8) return setState(() => error = 'Use at least 8 characters.');
    if (a.text != b.text) return setState(() => error = 'The two passwords are different.');
    Navigator.pop(context, a.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Backup password', style: TextStyle(fontWeight: FontWeight.w700)),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: C.amberSoft, borderRadius: BorderRadius.circular(12)),
                child: const Text(
                    'Write this password on paper and keep it safe. Without it, no one — including you — can open the backups.',
                    style: TextStyle(fontSize: 14, color: Color(0xFF78350F), height: 1.4)),
              ),
              const SizedBox(height: 16),
              TextField(
                  controller: a,
                  obscureText: !show,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'New backup password (8+ characters)')),
              const SizedBox(height: 12),
              TextField(controller: b, obscureText: !show, decoration: const InputDecoration(labelText: 'Same password again')),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: show,
                onChanged: (v) => setState(() => show = v == true),
                title: const Text('Show password'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              if (error != null) Text(error!, style: const TextStyle(color: C.red, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _ok, child: const Text('Save password')),
        ],
      );
}

class _AskPassword extends StatefulWidget {
  const _AskPassword({this.initial});
  final String? initial;
  @override
  State<_AskPassword> createState() => _AskPasswordState();
}

class _AskPasswordState extends State<_AskPassword> {
  late final c = TextEditingController(text: widget.initial ?? '');
  bool show = false;
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Backup password', style: TextStyle(fontWeight: FontWeight.w700)),
        content: SizedBox(
          width: 440,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: c,
              obscureText: !show,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Password used when the backup was made'),
              onSubmitted: (_) => Navigator.pop(context, c.text),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: show,
              onChanged: (v) => setState(() => show = v == true),
              title: const Text('Show password'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Open backup')),
        ],
      );
}

class _ChooseMode extends StatelessWidget {
  const _ChooseMode();
  @override
  Widget build(BuildContext context) {
    Widget option(String value, IconData icon, String title, String note) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: C.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.borderStrong)),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.pop(context, value),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  Icon(icon, color: C.blue),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Text(note, style: const TextStyle(fontSize: 14, color: C.ink3, height: 1.35)),
                    ]),
                  ),
                  const Icon(Icons.chevron_right, color: C.ink4),
                ]),
              ),
            ),
          ),
        );
    return AlertDialog(
      title: const Text('Automatic backup', style: TextStyle(fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 480,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          option('existing', Icons.folder_open_outlined, 'Use my existing backup file',
              'Already have a CardioReg backup in Google Drive? Pick it. Anything missing on this tablet is brought back first.'),
          option('new', Icons.note_add_outlined, 'Create a new backup file', 'First time using backup.'),
        ]),
      ),
      actions: [OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}
