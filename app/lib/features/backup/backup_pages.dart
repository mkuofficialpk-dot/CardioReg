import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../domain/domain.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show fmtDate, isoDate, toast;
import '../../widgets/kit.dart';
import 'backup_model.dart';

Future<bool> _push(BuildContext context, Widget page) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => page)) ?? false;

/// Turns on automatic backup, or gives it another place. True when it is on.
Future<bool> openTurnOnBackup(BuildContext context, Person by) => _push(context, TurnOnBackupPage(by: by));

/// Brings records back from a file. [by] is null on a new device. True when a backup was used.
Future<bool> openRestore(BuildContext context, Person? by, {bool keep = false}) => _push(context, RestorePage(by: by, keep: keep));

const _askConsultant = 'Ask the consultant to turn on automatic backup.';

/// Settings › Backup and restore.
class BackupPage extends StatefulWidget {
  const BackupPage({super.key, required this.person, this.records});
  final Person person;

  /// How many records are on this device.
  final int? records;
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> with UsesServices {
  late final model = BackupModel(app.backups, app.audit, widget.person);

  @override
  void initState() {
    super.initState();
    model.load();
  }

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _now() async {
    final ok = await model.backUpNow();
    if (mounted) toast(context, ok ? 'Backup saved.' : (model.auto.error ?? 'The backup could not be saved.'));
  }

  Future<void> _turnOn() async {
    final ok = await openTurnOnBackup(context, widget.person);
    await model.load();
    if (ok && mounted) toast(context, 'Automatic backup is on.');
  }

  Future<void> _copy() async {
    if (model.hasPassword == false && !await showPasswordSheet(context, model)) return;
    final ok = await model.saveCopy();
    if (mounted && (ok || model.error != null)) toast(context, ok ? 'Copy saved. It opens with the backup password.' : model.error!);
  }

  Future<void> _password() async {
    if (await showPasswordSheet(context, model) && mounted) {
      toast(context, 'Backup password saved. Older copies still open with the old one.');
    }
  }

  Future<void> _off() async {
    final yes = await kitConfirm(context,
        title: 'Turn off automatic backup?',
        text: 'The file already saved stays where it is, but new changes will not reach it.',
        yes: 'Turn off',
        no: 'Keep it on',
        danger: true);
    if (yes) await model.turnOff();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final auto = model.auto, manage = model.canManage, records = widget.records;
          final failed = auto.on && auto.error != null;
          final working = auto.running || model.busy != null;
          return KitPage(title: 'Backup and restore', children: [
            if (auto.on && !failed)
              _Saved(
                title: auto.running ? 'Saving now…' : (auto.last == null ? 'Not saved yet' : 'Saved ${backupAge(auto.last!)}'),
                text: '${auto.name}. ${auto.dirty ? 'New changes are saved in a moment.' : 'It saves again 20 seconds after any change.'}',
              )
            else
              KitCaution(
                title: failed ? 'Automatic backup could not save' : 'Automatic backup is off',
                text: failed
                    ? auto.error!
                    : manage
                        ? 'If this device is lost, its records are lost too. Turn it on once and CardioReg keeps one encrypted file up to date by itself.'
                        : _askConsultant,
                action: manage || (failed && model.hasPassword == true)
                    ? FilledButton(onPressed: working ? null : _turnOn, child: Text(failed ? 'Choose the place again' : 'Turn on automatic backup'))
                    : null,
              ),
            const SizedBox(height: 16),
            KitGroup(children: [
              if (auto.on) ...[
                KitRow(
                  leading: const Icon(Icons.cloud_upload_outlined, color: C.ink3),
                  title: 'Back up now',
                  detail: [if (records != null) '$records ${records == 1 ? 'record' : 'records'}', if (auto.size != null) fileSize(auto.size!)].join(', '),
                  trailing: auto.running ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : rowArrow,
                  onTap: working ? null : _now,
                ),
                if (manage)
                  KitRow(
                    leading: const Icon(Icons.drive_file_move_outlined, color: C.ink3),
                    title: 'Change location',
                    detail: 'Now in ${auto.name}',
                    trailing: rowArrow,
                    onTap: working ? null : _turnOn,
                  ),
              ],
              KitRow(
                leading: const Icon(Icons.key_outlined, color: C.ink3),
                title: 'Backup password',
                detail: switch (model.hasPassword) {
                  null => '',
                  false => 'Not set yet',
                  true => model.passwordSet == null ? 'Set' : 'Set on ${fmtDate(isoDate(model.passwordSet!))}',
                },
                value: manage ? (model.hasPassword == true ? 'Change' : 'Set') : null,
                onTap: manage && model.hasPassword != null ? _password : null,
              ),
              KitRow(
                leading: const Icon(Icons.save_alt, color: C.ink3),
                title: 'Save an extra copy',
                detail: model.busy ?? (!manage && model.hasPassword == false ? 'The consultant sets a backup password first' : 'A separate file with today’s date'),
                trailing: rowArrow,
                onTap: working || (!manage && model.hasPassword != true) ? null : _copy,
              ),
            ]),
            if (manage) ...[
              const KitHeading('Bring records back'),
              KitGroup(children: [
                KitRow(
                  leading: const Icon(Icons.settings_backup_restore, color: C.ink3),
                  title: 'Restore from a backup',
                  detail: 'Adds missing records, deletes nothing',
                  trailing: rowArrow,
                  onTap: working
                      ? null
                      : () async {
                          await openRestore(context, widget.person);
                          await model.load();
                        },
                ),
              ]),
              if (auto.on) ...[
                const SizedBox(height: 14),
                KitGroup(children: [_RedRow(icon: Icons.cloud_off_outlined, text: 'Turn off automatic backup', onTap: _off)]),
              ],
            ],
          ]);
        },
      );
}

class _Saved extends StatelessWidget {
  const _Saved({required this.title, required this.text});
  final String title, text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontSize: 14.5, color: C.greenInk, height: 1.45),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(text),
          ]),
        ),
      );
}

class _RedRow extends StatelessWidget {
  const _RedRow({required this.icon, required this.text, required this.onTap});
  final IconData icon;
  final String text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(children: [
                Icon(icon, color: C.ink3),
                const SizedBox(width: 14),
                Expanded(child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.red))),
              ]),
            ),
          ),
        ),
      );
}

/// The two boxes of a new backup password, with one eye for both.
class _NewPassword extends StatefulWidget {
  const _NewPassword({required this.first, required this.again, this.error});
  final TextEditingController first, again;
  final String? error;
  @override
  State<_NewPassword> createState() => _NewPasswordState();
}

class _NewPasswordState extends State<_NewPassword> {
  bool hidden = true;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(builder: (context, box) {
          final fields = [
            KitField(
                label: 'New password',
                controller: widget.first,
                hidden: hidden,
                onShow: () => setState(() => hidden = !hidden),
                under: 'At least ${BackupModel.shortestPassword} characters'),
            KitField(label: 'Same password again', controller: widget.again, hidden: hidden),
          ];
          return box.maxWidth > 560
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 14, children: [for (final f in fields) Expanded(child: f)])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 14, children: fields);
        }),
        if (widget.error != null) KitFieldError(widget.error!),
        const SizedBox(height: 12),
        const Text('Write it on paper and keep it away from this device. Without it nobody can open the backup, not even you.',
            style: TextStyle(fontSize: 13.5, color: C.amberInk, height: 1.5)),
      ]);
}

/// Sets or changes the backup password. True when it was saved.
Future<bool> showPasswordSheet(BuildContext context, BackupModel model) async {
  model.error = null;
  return await kitSheet<bool>(context, plain: false, builder: (_) => _PasswordSheet(model)) ?? false;
}

class _PasswordSheet extends StatefulWidget {
  const _PasswordSheet(this.model);
  final BackupModel model;
  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> {
  final first = TextEditingController(), again = TextEditingController();
  bool saving = false;

  @override
  void dispose() {
    first.dispose();
    again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => saving = true);
    final ok = await widget.model.changePassword(first.text, again.text);
    if (!mounted) return;
    setState(() => saving = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => KitSheetBody(
        footer: FilledButton(onPressed: saving ? null : _save, child: Text(saving ? 'Saving…' : 'Save password')),
        child: ListenableBuilder(
          listenable: widget.model,
          builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const KitSheetTitle('Backup password'),
            _NewPassword(first: first, again: again, error: widget.model.error),
          ]),
        ),
      );
}

/// One password, one place. After that the backup looks after itself.
class TurnOnBackupPage extends StatefulWidget {
  const TurnOnBackupPage({super.key, required this.by});
  final Person by;
  @override
  State<TurnOnBackupPage> createState() => _TurnOnBackupPageState();
}

class _TurnOnBackupPageState extends State<TurnOnBackupPage> with UsesServices {
  late final model = BackupModel(app.backups, app.audit, widget.by);
  final first = TextEditingController(), again = TextEditingController();

  @override
  void initState() {
    super.initState();
    model.load();
  }

  @override
  void dispose() {
    model.dispose();
    first.dispose();
    again.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (await model.turnOn(first: first.text, again: again.text) && mounted) Navigator.pop(context, true);
  }

  Future<void> _existing() async {
    if (await openRestore(context, widget.by, keep: true) && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final has = model.hasPassword, allowed = model.canManage || has == true, busy = model.busy != null;
          return KitPage(
            title: model.auto.on ? 'Change location' : 'Turn on backup',
            actions: [
              if (allowed) ...[
                FilledButton(onPressed: busy || has == null ? null : _choose, child: Text(model.busy ?? 'Choose where to save')),
                TextButton(onPressed: busy ? null : _existing, child: const Text('I already have a backup file')),
              ],
            ],
            children: [
              const KitGroup(children: [
                Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('CardioReg keeps one encrypted file up to date by itself, for example in your Google Drive.',
                      style: TextStyle(fontSize: 15.5, color: C.ink2, height: 1.5)),
                ),
              ]),
              if (!allowed) const KitNote(Icons.info_outline, _askConsultant),
              if (allowed && has == false) ...[
                const KitHeading('Backup password'),
                KitGroup(children: [
                  Padding(padding: const EdgeInsets.all(16), child: _NewPassword(first: first, again: again, error: model.error)),
                ]),
              ] else if (model.error != null)
                KitFieldError(model.error!),
              if (allowed) const KitNote(Icons.info_outline, 'Android asks where to save, once. For Google Drive, open the menu at the top left there and choose Drive.'),
            ],
          );
        },
      );
}

/// Chooses a file, opens it with its password, and adds what is missing here.
class RestorePage extends StatefulWidget {
  const RestorePage({super.key, required this.by, this.keep = false});

  /// Null on a new device.
  final Person? by;

  /// The person came to keep using this file for automatic backup.
  final bool keep;
  @override
  State<RestorePage> createState() => _RestorePageState();
}

class _RestorePageState extends State<RestorePage> with UsesServices {
  late final model = BackupModel(app.backups, app.audit, widget.by);
  final password = TextEditingController();
  bool hidden = true;

  @override
  void initState() {
    super.initState();
    model.load();
    password.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    model.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> _openFile() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await model.openFile(password.text);
  }

  Future<void> _bringBack() async {
    final missing = model.contents!.missing;
    final back = missing == 0 ? (0, 0) : await model.bringBack();
    if (back == null || !mounted) return;
    final auto = model.auto;
    // Keep one file, not two: the same file goes on as the automatic backup.
    if (widget.keep ||
        !auto.on &&
            await kitConfirm(context,
                title: 'Keep backing up to this file?', text: 'CardioReg keeps this same file up to date from now on.', yes: 'Use this file', no: 'Not now')) {
      if (!await model.useFile() && widget.keep) return;
    }
    if (!mounted) return;
    final (records, people) = back;
    final text = missing == 0
        ? 'All records of this backup are already here.'
        : 'Brought back $records ${records == 1 ? 'record' : 'records'}${people > 0 ? ' and $people ${people == 1 ? 'person' : 'people'}' : ''}.';
    toast(context, model.error == null ? text : '$text ${model.error}');
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final file = model.file, inside = model.contents, busy = model.busy;
          return KitPage(
            title: 'Restore from a backup',
            actions: [
              if (file == null)
                FilledButton(onPressed: busy != null ? null : model.pickFile, child: Text(busy ?? 'Choose the backup file'))
              else if (inside == null)
                FilledButton(onPressed: busy != null || password.text.isEmpty ? null : _openFile, child: Text(busy ?? 'Open backup'))
              else
                FilledButton(
                    onPressed: busy != null ? null : _bringBack,
                    child: Text(busy ??
                        (inside.missing > 0
                            ? 'Bring back ${inside.missing} ${inside.missing == 1 ? 'record' : 'records'}'
                            : widget.keep
                                ? 'Use this file'
                                : 'Done'))),
            ],
            children: [
              const KitHeading('Backup file'),
              KitGroup(children: [
                KitRow(
                  leading: const Icon(Icons.description_outlined, color: C.ink3),
                  title: file?.name ?? 'No file chosen',
                  detail: file == null ? 'It ends in .crbackup, for example in your Google Drive' : fileSize(file.bytes.length),
                  value: file == null ? null : 'Change',
                  onTap: busy != null ? null : model.pickFile,
                ),
              ]),
              if (file != null && inside == null) ...[
                const KitHeading('Backup password'),
                KitGroup(children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: KitField(
                      label: 'Password used when the backup was made',
                      controller: password,
                      hidden: hidden,
                      onShow: () => setState(() => hidden = !hidden),
                      under: 'It is the password you wrote on paper. Without it, nobody can open the file.',
                    ),
                  ),
                ]),
              ],
              if (model.error != null) KitFieldError(model.error!),
              if (inside != null) ...[
                const KitHeading('In this backup'),
                KitGroup(children: [
                  KitRow(
                    leading: const Icon(Icons.folder_shared_outlined, color: C.ink3),
                    title: '${inside.records} ${inside.records == 1 ? 'record' : 'records'}',
                    detail: inside.made == null ? null : 'Saved on ${fmtDate(isoDate(inside.made!))}',
                  ),
                  KitRow(
                    leading: Icon(inside.missing == 0 ? Icons.check_circle_outline : Icons.settings_backup_restore, color: inside.missing == 0 ? C.greenInk : C.ink3),
                    title: inside.missing == 0 ? 'All of them are already here' : '${inside.missing} are missing here, or newer in the file',
                  ),
                ]),
                const KitNote(Icons.info_outline, 'Nothing on this device is deleted.'),
              ],
            ],
          );
        },
      );
}
