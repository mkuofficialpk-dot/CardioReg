import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/ui/ai_copy.dart';
import '../ai/ui/ai_settings_screen.dart';
import '../data/biometric.dart';
import '../data/import_parser.dart';
import '../data/secure_window.dart';
import '../domain/domain.dart';
import '../data/prefs.dart';
import '../app/services.dart';
import '../app/session.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/floating_dock.dart';
import 'backup.dart';
import 'icu_panel.dart' show IcuDrugSettings;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.person});
  final Person person;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with UsesServices {
  String sec = 'backup';
  bool shots = false;
  String unit = '';
  bool bioAvail = false, bioOn = false;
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
    final t = await app.team.people();
    final a = await app.audit.recent(limit: 150);
    final c = await app.patients.count();
    final sh = await Prefs.allowScreenshots();
    final un = await Prefs.get('unit_name') ?? '';
    final ba = await Biometric.available();
    final bo = await Biometric.enabledFor(widget.person);
    final tr = await app.patients.deleted(widget.person);
    if (mounted) {
      setState(() {
        shots = sh;
        unit = un;
        bioAvail = ba;
        bioOn = bo;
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
    await app.team.remove(p, widget.person);
    _load();
  }

  /// The AI settings are screens of their own (reader module look); every other topic opens in place.
  void _open(String topic) {
    if (topic == 'ai') {
      Navigator.push(context, AiSettingsPage.route(widget.person));
    } else {
      setState(() => sec = topic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final menu = [
      ('backup', 'Backup & restore', ''),
      ('trash', 'Recently deleted', trash.isEmpty ? '' : '${trash.length}'),
      ('ai', AiCopy.title, ''),
      ('reader', 'Claude Reader setup', ''),
      ('team', 'Team', '${team.length}'),
      ('security', 'Security & audit log', ''),
      ('icu', 'ICU drugs', ''),
      // The floating bottom bar is phone only.
      if (isPhone(context)) ('display', 'Display', ''),
      ('help', 'Help: how to…', ''),
      ('about', 'Storage & about', ''),
    ];
    if (isPhone(context)) {
      // + the floating bottom bar, so the end of each topic can scroll clear of it.
      return ListView(padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
        Row(children: [
          const Expanded(child: Text('Settings', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
          OutlinedButton.icon(onPressed: Session.i.lock, icon: const Icon(Icons.lock_outline), label: const Text('Lock')),
        ]),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final m in menu) ...[
              Pill(label: m.$2, dark: true, selected: sec == m.$1, onTap: () => _open(m.$1)),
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
        if (sec == 'icu') const IcuDrugSettings(),
        if (sec == 'display') ..._display(),
        if (sec == 'help') ..._help(),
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
                  onTap: () => _open(m.$1),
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
          if (sec == 'icu') const IcuDrugSettings(),
          if (sec == 'display') ..._display(),
        if (sec == 'help') ..._help(),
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
                        await app.patients.deleteForever(c, widget.person);
                        await _load();
                        if (mounted) toast(context, 'Deleted forever.');
                      },
                      child: const Text('Delete forever'),
                    ),
                    const SizedBox(width: 4),
                  ],
                  FilledButton(
                    onPressed: () async {
                      await app.patients.restore(c, widget.person);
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

  List<Widget> _display() => [
        const Text('Display', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 16),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: ValueListenableBuilder<bool>(
            valueListenable: DockPrefs.keepOpen,
            builder: (context, keep, _) => SwitchListTile(
              value: keep,
              onChanged: DockPrefs.setKeepOpen,
              secondary: const Icon(Icons.call_to_action_outlined, color: C.blue),
              title: const Text('Keep the bottom bar open', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              subtitle: const Text(
                  'Off: while you scroll down, the bar at the bottom shrinks to the tab you are on. It opens again when you scroll up a little, reach the top or the end, or tap it. On: it always stays open. Only on this phone.',
                  style: TextStyle(fontSize: 14, color: C.ink3)),
            ),
          ),
        ),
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
            value: bioOn,
            onChanged: !bioAvail
                ? null
                : (v) async {
                    if (v) {
                      final ok = await Biometric.verify('Confirm your fingerprint to turn on fingerprint unlock');
                      if (!ok) return;
                    }
                    await Biometric.setEnabled(widget.person, v);
                    await app.audit.add(widget.person, v ? 'fingerprint on' : 'fingerprint off');
                    setState(() => bioOn = v);
                  },
            secondary: const Icon(Icons.fingerprint, color: C.blue),
            title: Text('Fingerprint unlock for ${widget.person.name}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            subtitle: Text(
                bioAvail
                    ? 'Unlock with your fingerprint. Your PIN keeps working too. Each person turns this on for themselves.'
                    : 'This device has no fingerprint set up. Add one in Android settings first.',
                style: const TextStyle(fontSize: 14, color: C.ink3)),
          ),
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
                    await app.audit.add(widget.person, v ? 'screenshots allowed' : 'screenshots blocked');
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

  static const _guides = <(IconData, String, List<String>)>[
    (Icons.person_add_alt, 'Add a patient', [
      'Patients › New patient.',
      'Type the MR number. If the patient already exists, open the record or add a new operation.',
      'Choose the procedure — sections that don’t apply are hidden.',
      'Choose how to fill it: type, scan a printed form, or import from Claude. Everything saves as you type.',
    ]),
    (Icons.document_scanner_outlined, 'Scan a printed form', [
      'New patient › Scan printed form (or ⋮ › Scan inside a record).',
      'Photograph the pages flat and well lit. The text is read on the tablet — no internet.',
      'Check each value against the page (tap a page to zoom), then Add values.',
      'In the record, amber values still need Confirm. Handwriting reads better with Import from Claude.',
    ]),
    (Icons.content_paste_go_outlined, 'Import a handwritten file with Claude', [
      'One time: Settings › Claude Reader setup › Copy instructions, and paste them into a Claude project.',
      'Send photos of the file to that project. Copy Claude’s reply.',
      'New patient › Import from Claude. Review New / Different / Same values, then Add.',
      'Confirm each amber value in the record.',
    ]),
    (Icons.monitor_heart_outlined, 'Record an ICU stay', [
      'Open the patient › ICU stay › Start ICU record.',
      'Set the ICU arrival time first (written at the top of the flow sheet). Every hour is counted from it.',
      'Add hour for each column of the sheet: vitals, GCS, support, urine, drains and infusions in mL/h.',
      'Add events (intubated, extubated, blood, back to theatre), ABG / labs, and shift fluid totals.',
      'Ventilation hours, ICU hours, VIS, AKI, drains and fluid balance are worked out and filled in for you.',
      'Read flow sheets with Claude: send the sheet photos to your Reader project, copy the reply, then ICU stay › Read flow sheet with Claude.',
      'For research: Explore filters (VIS band, ventilation band, fluid balance) and Export › ICU research data (time points 0–72 h).',
    ]),
    (Icons.manage_search, 'Find a group of patients', [
      'Explore › Filter. Tap a quick filter or Add filter for any field.',
      'The count updates instantly. Combine filters; use Match any for “either”.',
      'Save group keeps the rule; new matching patients join automatically.',
    ]),
    (Icons.insights_outlined, 'Analyse a group', [
      'Explore › Analyse. Describe gives a Table 1; Compare splits by any field and picks the right test.',
      'Outcomes shows rates with 95% confidence intervals; Trends and Risk check show charts.',
      'PDF report, CSV or Copy shares the result. Ask Claude sends the data without names.',
    ]),
    (Icons.ios_share, 'Give evidence or data to someone', [
      'Patients › Export (or Explore › Export for a filtered group).',
      'Case log for evidence, Full dataset for research, or Columns I choose.',
      'Turn on Hide names before sharing outside the team.',
    ]),
    (Icons.picture_as_pdf_outlined, 'Print a case summary', [
      'Open the patient › ⋮ › Case summary.',
      'Print or share the PDF. You can hide the name or leave out unchecked values.',
    ]),
    (Icons.event_note_outlined, 'Do follow-ups', [
      'Patients › Follow-ups shows overdue, this week and later.',
      'Tap a patient, enter the visit date and findings in the Follow-up section. The next review is scheduled automatically.',
    ]),
    (Icons.cloud_done_outlined, 'Keep data safe', [
      'Settings › Backup & restore › Turn on automatic backup, and choose Google Drive once.',
      'Write the backup password on paper. Without it, backups cannot be opened.',
      'New tablet: install CardioReg › Restore from a backup.',
    ]),
    (Icons.delete_outline, 'Undo or recover', [
      'Undo in the record reverses recent changes.',
      'Deleted records go to Settings › Recently deleted, where they can be restored.',
    ]),
  ];

  List<Widget> _help() => [
        const Text('Help: how to…', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('Short steps for every feature.', style: TextStyle(fontSize: 14, color: C.ink3)),
        const SizedBox(height: 16),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final g in _guides)
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  leading: Icon(g.$1, color: C.blue),
                  title: Text(g.$2, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < g.$3.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          CircleAvatar(
                              radius: 12,
                              backgroundColor: C.blueSoft,
                              child: Text('${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.blueDark))),
                          const SizedBox(width: 10),
                          Expanded(child: Text(g.$3[i], style: const TextStyle(fontSize: 15, color: C.ink2, height: 1.45))),
                        ]),
                      ),
                  ],
                ),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              await Prefs.set('explore_tip_seen', null);
              if (mounted) toast(context, 'The Explore tip will show again next time you open Explore.');
            },
            icon: const Icon(Icons.lightbulb_outline),
            label: const Text('Show the Explore tip again'),
          ),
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
            _infoRow('Version', 'CardioReg 2.7 · records, scores, import & scan, backup, exports, follow-ups, explore & analyse'),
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

class _AddPersonState extends State<_AddPerson> with UsesServices {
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
    await app.team.add(name.text, role, pin.text, widget.by);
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
