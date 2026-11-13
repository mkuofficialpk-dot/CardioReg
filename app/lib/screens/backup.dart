import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/backup_codec.dart';
import '../data/store.dart';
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
    var pw = await Prefs.backupPassword();
    if (pw == null) {
      if (!context.mounted) return false;
      pw = await setPassword(context);
      if (pw == null) return false;
    }
    if (!context.mounted) return false;
    final password = pw;
    final bytes = await _busy(context, 'Encrypting backup…', () async {
      return BackupCodec.encode(await Store.i.snapshot(), password);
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
    await Store.i.log(by, 'backup', null, '${(bytes.length / 1024).toStringAsFixed(0)} KB');
    if (context.mounted) toast(context, 'Backup saved. Keep the backup password safe — the file opens only with it.');
    return true;
  }

  /// Asks for a new backup password (twice). Returns it, or null if cancelled.
  static Future<String?> setPassword(BuildContext context) async {
    final pw = await showDialog<String>(context: context, builder: (_) => const _PasswordDialog());
    if (pw != null) await Prefs.set('backup_password', pw);
    return pw;
  }

  /// Picks a backup file and merges it in. [by] is null on a new tablet (no one set up yet).
  static Future<bool> restore(BuildContext context, Person? by) async {
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(dialogTitle: 'Choose a CardioReg backup', withData: true);
    } catch (e) {
      if (context.mounted) toast(context, 'Could not open the file: $e');
      return false;
    }
    final bytes = picked?.files.single.bytes;
    if (bytes == null || !context.mounted) return false;

    Map<String, Object?>? snap;
    var pw = await Prefs.backupPassword();
    while (snap == null) {
      if (!context.mounted) return false;
      pw = await showDialog<String>(context: context, builder: (_) => _AskPassword(initial: pw));
      if (pw == null || !context.mounted) return false;
      final tryPw = pw;
      try {
        snap = await _busy(context, 'Opening backup…', () => BackupCodec.decode(bytes, tryPw));
      } on BackupError catch (e) {
        if (context.mounted) toast(context, e.message);
        pw = null;
      }
    }
    if (!context.mounted) return false;
    final n = (snap['cases'] as List?)?.length ?? 0;
    final when = fmtDate(snap['created_at']?.toString().substring(0, 10));
    final ok = await confirm(
      context,
      'Restore this backup?',
      'Backup from $when with $n records.\n\nNothing on this tablet is deleted. A record is replaced only if the backup has a newer version of it.',
      'Restore',
    );
    if (!ok || !context.mounted) return false;
    final data = snap;
    final (cases, people) = await _busy(context, 'Restoring…', () => Store.i.merge(data, by));
    if (pw != null) await Prefs.set('backup_password', pw);
    if (context.mounted) toast(context, 'Restored $cases records${people > 0 ? ' and $people team members' : ''}.');
    return true;
  }
}

/// Settings › Backup & restore.
class BackupSection extends StatefulWidget {
  const BackupSection({super.key, required this.person});
  final Person person;
  @override
  State<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends State<BackupSection> {
  DateTime? last;
  bool hasPw = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await Prefs.lastBackup();
    final p = await Prefs.backupPassword();
    if (mounted) {
      setState(() {
        last = l;
        hasPw = p != null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final age = last == null ? null : DateTime.now().difference(last!);
    final fresh = age != null && age.inHours < 24;
    final phone = isPhone(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Backup & restore', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      const SizedBox(height: 16),
      Panel(
        child: Builder(builder: (context) {
          final status = Row(children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: fresh ? C.greenSoft : C.amberChip, borderRadius: BorderRadius.circular(14)),
              child: Icon(fresh ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, color: fresh ? C.greenInk : C.amberInk),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(last == null ? 'Never backed up' : 'Last backup ${backupAge(last!)}',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(fresh ? 'Encrypted file saved where you chose' : 'If this tablet is lost or broken, unsaved records are gone',
                    style: const TextStyle(fontSize: 14, color: C.ink3)),
              ]),
            ),
          ]);
          final button = FilledButton.icon(
            onPressed: () async {
              await Backup.backupNow(context, widget.person);
              _load();
            },
            icon: const Icon(Icons.backup_outlined),
            label: const Text('Back up now'),
          );
          return phone
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [status, const SizedBox(height: 14), button])
              : Row(children: [Expanded(child: status), const SizedBox(width: 16), button]);
        }),
      ),
      const SizedBox(height: 16),
      Panel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          _row(
            'How it works',
            'Tap Back up now, then choose Google Drive (or another place) on the "Save to" screen. '
                'The file is encrypted: without the backup password it cannot be opened, even by Google.',
            null,
          ),
          _row(
            'Backup password',
            hasPw
                ? 'Set. Write it down and keep it away from the tablet. It is needed to restore on a new tablet.'
                : 'Not set yet. You will be asked for one at the first backup.',
            OutlinedButton(
              onPressed: widget.person.canManageTeam
                  ? () async {
                      await Backup.setPassword(context);
                      _load();
                    }
                  : null,
              child: Text(hasPw ? 'Change' : 'Set'),
            ),
          ),
          _row(
            'Restore from a backup',
            'Choose a backup file. Nothing on this tablet is deleted; newer versions of records replace older ones.',
            OutlinedButton(
              onPressed: widget.person.canManageTeam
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
      const SizedBox(height: 12),
      const Text('Tip: back up at the end of each operating day. The home screen reminds you after 24 hours.',
          style: TextStyle(fontSize: 14, color: C.ink3, height: 1.45)),
    ]);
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
