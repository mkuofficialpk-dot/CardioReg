import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/import_parser.dart';
import '../data/secure_window.dart';
import '../data/store.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'backup.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.person});
  final Person person;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String sec = 'backup';
  bool shots = false;
  String unit = '';
  List<Person> team = [];
  List<Map<String, Object?>> audit = [];
  List<CaseRecord> trash = [];
  int count = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await Store.i.people();
    final a = await Store.i.auditLog(limit: 150);
    final c = await Store.i.caseCount();
    final sh = await Prefs.allowScreenshots();
    final un = await Prefs.get('unit_name') ?? '';
    final tr = (await Store.i.deletedCases()).where(widget.person.canSee).toList();
    if (mounted) {
      setState(() {
        shots = sh;
        unit = un;
        trash = tr;
        team = t;
        audit = a;
        count = c;
      });
    }
  }

  Future<void> _addPerson() async {
    final added = await showDialog<bool>(context: context, builder: (_) => _AddPerson(by: widget.person));
    if (added == true) {
      await _load();
      if (mounted) toast(context, 'Person added. They can now unlock with their own PIN.');
    }
  }

  Future<void> _remove(Person p) async {
    final ok = await confirm(context, 'Remove ${p.name}?',
        'They will no longer be able to unlock CardioReg. Records they entered stay, with their name.', 'Remove',
        danger: true);
    if (!ok) return;
    await Store.i.removePerson(p, widget.person);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final menu = [
      ('backup', 'Backup & restore', ''),
      ('trash', 'Recently deleted', trash.isEmpty ? '' : '${trash.length}'),
      ('reader', 'Claude Reader setup', ''),
      ('team', 'Team', '${team.length}'),
      ('security', 'Security & audit log', ''),
      ('about', 'Storage & about', ''),
    ];
    if (isPhone(context)) {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 24), children: [
        Row(children: [
          const Expanded(child: Text('Settings', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
          OutlinedButton.icon(onPressed: Session.i.lock, icon: const Icon(Icons.lock_outline), label: const Text('Lock')),
        ]),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final m in menu) ...[
              Pill(label: m.$2, dark: true, selected: sec == m.$1, onTap: () => setState(() => sec = m.$1)),
              const SizedBox(width: 8),
            ],
          ]),
        ),
        const SizedBox(height: 20),
        if (sec == 'backup') BackupSection(person: widget.person),
        if (sec == 'trash') ..._trash(),
        if (sec == 'reader') ..._reader(),
        if (sec == 'team') ..._team(),
        if (sec == 'security') ..._security(),
        if (sec == 'about') ..._about(),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        width: 280,
        padding: const EdgeInsets.fromLTRB(12, 22, 12, 12),
        decoration: const BoxDecoration(color: C.surface, border: Border(right: BorderSide(color: C.border))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Text('Settings', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          ),
          for (final m in menu)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Material(
                color: sec == m.$1 ? C.blueSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => sec = m.$1),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(children: [
                      Expanded(
                        child: Text(m.$2,
                            style: TextStyle(
                                fontSize: 15,
                                color: sec == m.$1 ? C.blueDark : C.ink2,
                                fontWeight: sec == m.$1 ? FontWeight.w600 : FontWeight.w500)),
                      ),
                      Text(m.$3, style: const TextStyle(fontSize: 13, color: C.ink4)),
                    ]),
                  ),
                ),
              ),
            ),
          const Spacer(),
          OutlinedButton.icon(onPressed: Session.i.lock, icon: const Icon(Icons.lock_outline), label: const Text('Lock now')),
          const SizedBox(height: 8),
          Text('Signed in as ${widget.person.name}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: C.ink3)),
        ]),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(32, 26, 32, 32), children: [
          if (sec == 'backup') BackupSection(person: widget.person),
          if (sec == 'trash') ..._trash(),
          if (sec == 'reader') ..._reader(),
        if (sec == 'team') ..._team(),
          if (sec == 'security') ..._security(),
          if (sec == 'about') ..._about(),
        ]),
      ),
    ]);
  }

  List<Widget> _trash() => [
        const Text('Recently deleted', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('Like a bin: deleted records wait here. Restore puts one back in the patient list; Delete forever removes it from the tablet.',
            style: TextStyle(fontSize: 14, color: C.ink3)),
        const SizedBox(height: 16),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            if (trash.isEmpty)
              const Padding(padding: EdgeInsets.all(18), child: Text('Nothing deleted.', style: TextStyle(color: C.ink3))),
            for (final c in trash)
              Container(
                constraints: const BoxConstraints(minHeight: 68),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.divider))),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.name.isEmpty ? 'No name' : c.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      Text(
                          [c.mrn, c.procedure, 'deleted by ${c.updatedBy ?? '—'} ${_when(c.updatedAt)}']
                              .where((e) => e.isNotEmpty)
                              .join(' · '),
                          style: const TextStyle(fontSize: 13, color: C.ink3)),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  if (widget.person.canDelete) ...[
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: C.red),
                      onPressed: () async {
                        final yes = await confirm(
                          context,
                          'Delete ${c.name.isEmpty ? 'this record' : c.name} forever?',
                          'It is removed from this tablet and cannot be brought back from here. '
                              'The next automatic backup removes it from the backup file too '
                              '(Google Drive may keep older versions of the file for about 30 days).',
                          'Delete forever',
                          danger: true,
                        );
                        if (!yes) return;
                        await Store.i.deleteForever(c, widget.person);
                        await _load();
                        if (mounted) toast(context, 'Deleted forever.');
                      },
                      child: const Text('Delete forever'),
                    ),
                    const SizedBox(width: 4),
                  ],
                  FilledButton(
                    onPressed: () async {
                      await Store.i.restore(c, widget.person);
                      await _load();
                      if (mounted) toast(context, '${c.name.isEmpty ? 'Record' : c.name} is back in the patient list.');
                    },
                    child: const Text('Restore'),
                  ),
                ]),
              ),
          ]),
        ),
      ];

  List<Widget> _reader() {
    final text = readerInstructions();
    Widget step(String n, String t) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(
                radius: 15,
                backgroundColor: C.blueSoft,
                child: Text(n, style: const TextStyle(color: C.blueDark, fontWeight: FontWeight.w700, fontSize: 14))),
            const SizedBox(width: 12),
            Expanded(child: Text(t, style: const TextStyle(fontSize: 15, height: 1.45, color: C.ink2))),
          ]),
        );
    return [
      const Text('Claude Reader setup', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      const Text('One time only. Lets Claude (or ChatGPT) read handwritten files in the exact format CardioReg imports.',
          style: TextStyle(fontSize: 14, color: C.ink3)),
      const SizedBox(height: 16),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          step('1', 'Tap Copy instructions below.'),
          step('2', 'In the Claude app: Projects › New project › name it "CardioReg Reader".'),
          step('3', 'Open the project’s instructions, paste, and save. (In ChatGPT: make a Project or Custom GPT and paste the same text.)'),
          step('4', 'For each patient: open the project, add photos of the file, send. Copy Claude’s reply, then in CardioReg choose Import from Claude.'),
          const SizedBox(height: 4),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (mounted) toast(context, 'Instructions copied. Paste them into the Claude project.');
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copy instructions'),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: C.amberSoft, borderRadius: BorderRadius.circular(12)),
        child: const Text(
            'Privacy: photos you send to Claude or ChatGPT leave this tablet. Cover or crop out the patient’s name and phone '
            'number before taking the photo, and follow your hospital’s rules.',
            style: TextStyle(fontSize: 14, color: Color(0xFF78350F), height: 1.4)),
      ),
      const SizedBox(height: 16),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text('See the instructions', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: C.nav, borderRadius: BorderRadius.circular(12)),
            child: SelectableText(text, style: const TextStyle(color: Color(0xFFE4E7EC), fontSize: 12, fontFamily: 'monospace', height: 1.4)),
          ),
        ],
      ),
    ];
  }

  List<Widget> _team() => [
        Row(children: [
          const Expanded(child: Text('Team', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
          if (widget.person.canManageTeam)
            FilledButton.icon(onPressed: _addPerson, icon: const Icon(Icons.person_add_alt), label: const Text('Add person')),
        ]),
        const SizedBox(height: 16),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final p in team)
              Container(
                constraints: const BoxConstraints(minHeight: 72),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.divider))),
                child: Row(children: [
                  CircleAvatar(
                      radius: 22,
                      backgroundColor: C.muted,
                      child: Text(p.initials, style: const TextStyle(fontWeight: FontWeight.w700, color: C.ink2))),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.id == widget.person.id ? '${p.name} (you)' : p.name,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      Text(p.role, style: const TextStyle(fontSize: 13, color: C.ink3)),
                    ]),
                  ),
                  if (widget.person.canManageTeam && p.id != widget.person.id)
                    TextButton(
                        style: TextButton.styleFrom(foregroundColor: C.red),
                        onPressed: () => _remove(p),
                        child: const Text('Remove')),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        const Text(
            'Each person unlocks with their own PIN. Every record shows who created it and who changed it last. '
            'Data entry accounts cannot delete records or manage the team.',
            style: TextStyle(fontSize: 14, color: C.ink3, height: 1.45)),
      ];

  List<Widget> _security() => [
        const Text('Security', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 16),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            _infoRow('Encryption', 'All records are in an encrypted database (SQLCipher, AES-256). The key is kept in the Android Keystore.'),
            _infoRow('Auto-lock', 'Locks after 2 minutes without a touch, and when the app is left in the background.'),
            _infoRow('Wrong PINs', 'From the 5th wrong PIN, unlocking pauses (30 seconds, doubling up to 1 hour). Closing the app does not reset it.'),
            _infoRow('Android cloud backup', 'Off. Only CardioReg’s own encrypted backup is used.'),
          ]),
        ),
        const SizedBox(height: 16),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: SwitchListTile(
            value: shots,
            onChanged: widget.person.canManageTeam
                ? (v) async {
                    await Prefs.set('allow_screenshots', v ? '1' : '0');
                    await SecureWindow.apply(allowScreenshots: v);
                    await Store.i.log(widget.person, v ? 'screenshots allowed' : 'screenshots blocked', null, null);
                    setState(() => shots = v);
                  }
                : null,
            title: const Text('Allow screenshots', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            subtitle: const Text(
                'On for the testing period, so problems can be sent as screenshots. Turn off before real patients: it keeps patient data out of screenshots and the recent-apps view.',
                style: TextStyle(fontSize: 14, color: C.ink3)),
          ),
        ),
        const SizedBox(height: 24),
        const Text('Audit log', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('Most recent first', style: TextStyle(fontSize: 13, color: C.ink3)),
        const SizedBox(height: 10),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            if (audit.isEmpty)
              const Padding(padding: EdgeInsets.all(18), child: Text('Nothing yet.', style: TextStyle(color: C.ink3))),
            for (final a in audit)
              Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.divider))),
                child: isPhone(context)
                    ? Text('${_when(a['at'])} · ${a['person'] ?? ''} · ${a['action']}${a['detail'] == null ? '' : ' · ${a['detail']}'}',
                        style: const TextStyle(fontSize: 13, color: C.ink2), maxLines: 3, overflow: TextOverflow.ellipsis)
                    : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                      width: 150,
                      child: Text(_when(a['at']), style: const TextStyle(fontSize: 13, color: C.ink3, fontFeatures: tabular))),
                  SizedBox(width: 160, child: Text('${a['person'] ?? ''}', style: const TextStyle(fontSize: 14))),
                  SizedBox(
                      width: 110,
                      child: Text('${a['action']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                  Expanded(
                      child: Text('${a['detail'] ?? ''}',
                          style: const TextStyle(fontSize: 13, color: C.ink3), maxLines: 2, overflow: TextOverflow.ellipsis)),
                ]),
              ),
          ]),
        ),
      ];

  List<Widget> _about() => [
        const Text('Storage & about', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 16),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.divider))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Hospital / unit name', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(unit.isEmpty ? 'Not set · printed at the top of case summaries and case logs' : unit,
                        style: const TextStyle(fontSize: 15, color: C.ink2)),
                  ]),
                ),
                OutlinedButton(
                  onPressed: widget.person.canManageTeam ? _editUnit : null,
                  child: Text(unit.isEmpty ? 'Set' : 'Change'),
                ),
              ]),
            ),
            _infoRow('Records on this tablet', '$count'),
            _infoRow('Where data is kept', 'Only on this tablet, plus the encrypted backup files you save.'),
            _infoRow('Version', 'CardioReg 2.5 · records, scores, import & scan, backup, exports, follow-ups'),
          ]),
        ),
      ];

  Future<void> _editUnit() async {
    final c = TextEditingController(text: unit);
    final v = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Hospital / unit name', style: TextStyle(fontWeight: FontWeight.w700)),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: c,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'e.g. Department of Cardiac Surgery, City Hospital'),
            onSubmitted: (t) => Navigator.pop(d, t),
          ),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Save')),
        ],
      ),
    );
    if (v == null) return;
    await Prefs.set('unit_name', v.trim().isEmpty ? null : v.trim());
    _load();
  }

  Widget _infoRow(String a, String b) {
    final ta = Text(a, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600));
    final tb = Text(b, style: const TextStyle(fontSize: 15, color: C.ink2, height: 1.4));
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.divider))),
      child: isPhone(context)
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [ta, const SizedBox(height: 4), tb])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 220, child: ta),
              Expanded(child: tb),
            ]),
    );
  }

  static String _when(Object? iso) {
    final d = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    if (d == null) return '';
    return '${fmtDate(isoDate(d))} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }
}

class _AddPerson extends StatefulWidget {
  const _AddPerson({required this.by});
  final Person by;
  @override
  State<_AddPerson> createState() => _AddPersonState();
}

class _AddPersonState extends State<_AddPerson> {
  final name = TextEditingController();
  final pin = TextEditingController();
  final pin2 = TextEditingController();
  String role = Roles.registrar;
  String? error;
  bool busy = false;

  Future<void> _save() async {
    final problem = name.text.trim().isEmpty
        ? 'Enter a name.'
        : !RegExp(r'^\d{6}$').hasMatch(pin.text)
            ? 'The PIN must be 6 digits.'
            : pin.text != pin2.text
                ? 'The two PINs are different.'
                : null;
    if (problem != null) {
      setState(() => error = problem);
      return;
    }
    setState(() => busy = true);
    await Store.i.addPerson(name.text, role, pin.text, widget.by);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)];
    return AlertDialog(
      title: const Text('Add person', style: TextStyle(fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
                controller: name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 16),
            const Text('Access', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in Roles.all) Pill(label: r, selected: role == r, onTap: () => setState(() => role = r)),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: TextField(
                    controller: pin,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: digits,
                    decoration: const InputDecoration(labelText: '6-digit PIN')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                    controller: pin2,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: digits,
                    decoration: const InputDecoration(labelText: 'Same PIN again')),
              ),
            ]),
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error!, style: const TextStyle(color: C.red, fontWeight: FontWeight.w600)),
            ],
          ]),
        ),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: busy ? null : _save, child: const Text('Add person')),
      ],
    );
  }
}
