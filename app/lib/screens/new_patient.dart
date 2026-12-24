import 'package:flutter/material.dart';

import '../capture/ui/capture_entry.dart';
import '../domain/domain.dart';
import '../app/services.dart';
import '../fields.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'import.dart';
import 'scan.dart';

/// Step 1: MR number (finds old patients first). Step 2: procedure template.
/// Returns the new record to the caller, which opens it.
class NewPatientScreen extends StatefulWidget {
  const NewPatientScreen({super.key, required this.person});
  final Person person;
  @override
  State<NewPatientScreen> createState() => _NewPatientScreenState();
}

class _NewPatientScreenState extends State<NewPatientScreen> with UsesServices {
  final mr = TextEditingController();
  final name = TextEditingController();
  List<CaseRecord> seen = [];

  /// Registered by another surgeon: said so, without showing whose.
  bool hidden = false;
  String? proc;
  bool busy = false;
  int _lookup = 0;

  Future<void> _check(String v) async {
    final n = ++_lookup;
    final m = await app.patients.byMrn(v, widget.person);
    if (mounted && n == _lookup) {
      setState(() {
        seen = m.records;
        hidden = m.hidden && m.records.isEmpty;
      });
    }
  }

  /// Creates the record, then opens the capture module for it; the record opens when the module closes.
  Future<void> _createAndCapture() async {
    setState(() => busy = true);
    final c = await app.patients.create(_newData(), widget.person);
    if (!mounted) return;
    final label = name.text.trim().isNotEmpty ? name.text.trim() : 'MR ${mr.text.trim().toUpperCase()}';
    var record = c;
    await CaptureEntry.open(
      context,
      caseId: c.id,
      patientLabel: label,
      onReview: (h) async {
        final updated = await Navigator.of(context).push<CaseRecord>(MaterialPageRoute(
          builder: (_) => ImportScreen(
            person: widget.person,
            target: record,
            preparsed: h.result,
            sources: h.sources,
            confirmedKeys: h.confirmed,
            intro: h.intro,
            sourceLabel: 'the file',
          ),
        ));
        if (updated == null) return false;
        record = updated;
        return true;
      },
    );
    if (mounted) Navigator.of(context).pop(record);
  }

  Map<String, Object?> _newData() => <String, Object?>{
        'mrn': mr.text.trim().toUpperCase(),
        if (name.text.trim().isNotEmpty) 'name': name.text.trim(),
        if (proc != null) 'procedure_category': proc,
        'surgeon': widget.person.name,
        'entered_by': widget.person.name,
      };

  Future<void> _create({CaseRecord? from}) async {
    setState(() => busy = true);
    final data = <String, Object?>{
      'mrn': mr.text.trim().toUpperCase(),
      if (name.text.trim().isNotEmpty) 'name': name.text.trim(),
      if (proc != null) 'procedure_category': proc,
      'surgeon': widget.person.name,
      'entered_by': widget.person.name,
    };
    if (from != null) {
      for (final k in patientKeys) {
        if (filled(from.data[k])) data[k] = from.data[k];
      }
    }
    final c = await app.patients.create(data, widget.person);
    if (mounted) Navigator.of(context).pop(c);
  }

  @override
  Widget build(BuildContext context) {
    final hasMr = mr.text.trim().length >= 2;
    final old = seen.isEmpty ? null : seen.first;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Container(
            height: 76,
            padding: const EdgeInsets.only(left: 12, right: 28),
            decoration: const BoxDecoration(color: C.surface, border: Border(bottom: BorderSide(color: C.border))),
            child: Row(children: [
              IconButton(
                  tooltip: 'Cancel',
                  iconSize: 24,
                  style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close)),
              const SizedBox(width: 8),
              const Text('Add a patient', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const _Step('1 · MR number', '— we check for old patients first'),
                    TextField(
                      controller: mr,
                      autofocus: true,
                      textCapitalization: TextCapitalization.characters,
                      style: const TextStyle(fontSize: 20, fontFeatures: tabular),
                      decoration: const InputDecoration(hintText: 'e.g. MR-240871', labelText: 'MR / Hospital number'),
                      onChanged: (v) {
                        setState(() {});
                        _check(v);
                      },
                    ),
                    const SizedBox(height: 10),
                    if (hidden)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: C.amberSoft, borderRadius: BorderRadius.circular(12)),
                        child: const Text(
                            'This MR number is already registered by another surgeon. Ask the consultant if you need access.',
                            style: TextStyle(fontSize: 14, color: Color(0xFF78350F))),
                      )
                    else if (old != null)
                      _OldPatient(
                        record: old,
                        count: seen.length,
                        onOpen: () => Navigator.of(context).pop(old),
                        onNewOp: busy ? null : () => _create(from: old),
                      )
                    else if (hasMr) ...[
                      const Text('New patient — not found on this tablet',
                          style: TextStyle(fontSize: 14, color: C.greenInk, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 12),
                      TextField(
                        controller: name,
                        textCapitalization: TextCapitalization.words,
                        style: const TextStyle(fontSize: 18),
                        decoration: const InputDecoration(labelText: 'Patient name (optional now)'),
                      ),
                    ],
                    const SizedBox(height: 28),
                    const _Step('2 · Procedure', '— hides sections that don’t apply'),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      for (final p in Fields.procedures)
                        Pill(label: p, dark: true, selected: proc == p, onTap: () => setState(() => proc = proc == p ? null : p)),
                    ]),
                    const SizedBox(height: 10),
                    Text(proc == null ? 'You can choose this later. All sections show until you do.' : Fields.templateNotes[proc]!,
                        style: const TextStyle(fontSize: 14, color: C.ink3)),
                    const SizedBox(height: 28),
                    const _Step('3 · How will you fill it?', ''),
                    Wrap(spacing: 12, runSpacing: 12, children: [
                      const _Way(icon: Icons.keyboard_outlined, title: 'Type it in', note: 'Big fields, number pads, autosave', on: true),
                      _Way(
                        icon: Icons.add_a_photo_outlined,
                        title: 'Add the patient’s file',
                        note: 'Camera, photos or PDF, sorted by page type',
                        enabled: hasMr && !busy && old == null && !hidden,
                        onTap: !hasMr || busy || old != null || hidden ? null : _createAndCapture,
                      ),
                      _Way(
                        icon: Icons.document_scanner_outlined,
                        title: 'Scan printed form',
                        note: 'Typed forms and reports · read on this tablet',
                        enabled: true,
                        onTap: () async {
                          final rec = await scanForm(context, widget.person);
                          if (rec != null && context.mounted) Navigator.of(context).pop(rec);
                        },
                      ),
                      _Way(
                        icon: Icons.content_paste_go_outlined,
                        title: 'Import from Claude',
                        note: 'For handwritten files · paste Claude’s reply',
                        enabled: true,
                        onTap: () async {
                          final rec = await Navigator.of(context).push<CaseRecord>(
                              MaterialPageRoute(builder: (_) => ImportScreen(person: widget.person)));
                          if (rec != null && context.mounted) Navigator.of(context).pop(rec);
                        },
                      ),
                    ]),
                  ]),
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
            decoration: const BoxDecoration(color: C.surface, border: Border(top: BorderSide(color: C.border))),
            child: Row(children: [
              if (!isPhone(context))
                const Expanded(
                  child: Text('Everything saves automatically. You can leave any field empty and come back.',
                      style: TextStyle(fontSize: 14, color: C.ink3)),
                ),
              Expanded(
                flex: isPhone(context) ? 1 : 0,
                child: SizedBox(
                  height: 56,
                  child: FilledButton(
                    onPressed: !hasMr || busy || old != null || hidden ? null : () => _create(),
                    child: Text(hasMr ? 'Create record and start typing' : 'Type the MR number first'),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.title, this.note);
  final String title, note;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          TextSpan(text: ' $note', style: const TextStyle(fontSize: 16, color: C.ink3)),
        ])),
      );
}

class _OldPatient extends StatelessWidget {
  const _OldPatient({required this.record, required this.count, required this.onOpen, required this.onNewOp});
  final CaseRecord record;
  final int count;
  final VoidCallback onOpen;
  final VoidCallback? onNewOp;

  @override
  Widget build(BuildContext context) {
    final d = record.data;
    final who = [record.name.isEmpty ? 'No name' : record.name, d['age'], d['sex']]
        .where((e) => e != null && e.toString().isNotEmpty)
        .join(', ');
    final last = [record.procedure, record.surgeryDate.isEmpty ? null : 'on ${fmtDate(record.surgeryDate)}']
        .where((e) => e != null && e.isNotEmpty)
        .join(' ');
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: C.blueSoft, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFA4BCFD))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
          CircleAvatar(
              radius: 22,
              backgroundColor: C.blue,
              child: Text(Person('', record.name.isEmpty ? '?' : record.name, '').initials,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Already in CardioReg: $who', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                  [if (last.isNotEmpty) last, if (count > 1) '$count operations on record'].join(' · '),
                  style: const TextStyle(fontSize: 13, color: C.ink2)),
            ]),
          ),
          if (!isPhone(context)) ...[
            OutlinedButton(onPressed: onOpen, child: const Text('Open record')),
            const SizedBox(width: 10),
            FilledButton(onPressed: onNewOp, child: const Text('Add new operation')),
          ],
        ]),
          if (isPhone(context)) ...[
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: onOpen, child: const Text('Open record'))),
              const SizedBox(width: 10),
              Expanded(child: FilledButton(onPressed: onNewOp, child: const Text('New operation'))),
            ]),
          ],
        ]),
      ),
    );
  }
}

class _Way extends StatelessWidget {
  const _Way({required this.icon, required this.title, required this.note, this.on = false, this.enabled = false, this.onTap});
  final IconData icon;
  final String title, note;
  final bool on, enabled;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final active = on || enabled;
    return Semantics(
      selected: on,
      enabled: active,
      button: onTap != null,
      child: Material(
        color: on ? C.blueSoft : (enabled ? C.surface : C.muted),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: on ? C.blue : (enabled ? C.borderStrong : C.border), width: on ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            width: isPhone(context) ? double.infinity : 270,
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Icon(icon, color: active ? C.blue : C.ink4),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: active ? C.ink : C.ink3)),
                  const SizedBox(height: 2),
                  Text(note, style: const TextStyle(fontSize: 13, color: C.ink3)),
                ]),
              ),
              if (on) const Icon(Icons.check_circle, color: C.blue),
              if (onTap != null) const Icon(Icons.chevron_right, color: C.ink4),
            ]),
          ),
        ),
      ),
    );
  }
}
