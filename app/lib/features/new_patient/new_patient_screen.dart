import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../capture/model/case_facts.dart';
import '../../capture/ui/capture_entry.dart';
import '../../domain/domain.dart';
import '../../fields.dart';
import '../../screens/scan.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show fmtDate, toast;
import '../../widgets/kit.dart';
import '../import_review/import_screen.dart';
import 'new_patient_model.dart';

/// Add a patient: MR number (finds old patients first), procedure, and how to fill the record (design v4 screen 1).
/// Pops with the record, which the caller opens.
class NewPatientScreen extends StatefulWidget {
  const NewPatientScreen({super.key, required this.person});
  final Person person;
  @override
  State<NewPatientScreen> createState() => _NewPatientScreenState();
}

class _NewPatientScreenState extends State<NewPatientScreen> with UsesServices {
  late final model = NewPatientModel(app.patients, widget.person);
  final _mrn = TextEditingController(), _name = TextEditingController();

  @override
  void dispose() {
    model.dispose();
    _mrn.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final made = switch (model.way) {
      FillWay.type => await _create(),
      FillWay.pages => await _addPages(),
      FillWay.scan => await scanForm(context, widget.person),
      FillWay.claude => await Navigator.of(context)
          .push<CaseRecord>(MaterialPageRoute(builder: (_) => ImportScreen(person: widget.person))),
    };
    if (made != null && mounted) Navigator.of(context).pop(made);
  }

  Future<CaseRecord?> _create({CaseRecord? from}) async {
    final record = await model.create(from: from);
    if (record == null && mounted) toast(context, 'The record could not be saved. Try again.');
    return record;
  }

  Future<void> _newOperation(CaseRecord from) async {
    final record = await _create(from: from);
    if (record != null && mounted) Navigator.of(context).pop(record);
  }

  /// Creates the record, then opens its pages; the record opens when they close.
  Future<CaseRecord?> _addPages() async {
    var record = await _create();
    if (record == null || !mounted) return record;
    await CaptureEntry.open(
      context,
      caseId: record.id,
      patientLabel: record.name.isNotEmpty ? record.name : 'MR ${record.mrn}',
      facts: CaseFacts.of(record.data),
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
    return record;
  }

  @override
  Widget build(BuildContext context) => KitTheme(
        child: Scaffold(
          backgroundColor: C.bg,
          body: SafeArea(
            bottom: false,
            child: ListenableBuilder(
              listenable: model,
              builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                KitBar(title: 'Add a patient', cross: true, onBack: () => Navigator.pop(context)),
                Expanded(child: KitBody(children: _form())),
                BottomActions(
                  centered: true,
                  hint: _hint,
                  children: [
                    FilledButton(
                      onPressed: model.canContinue ? _continue : null,
                      child: Text(!model.needsMrn || model.hasMrn ? 'Continue' : 'Type the MR number first'),
                    ),
                  ],
                ),
              ]),
            ),
          ),
        ),
      );

  String? get _hint => !model.needsMrn || !model.hasMrn
      ? null
      : model.elsewhere
          ? null
          : model.found.isNotEmpty
              ? 'Open the record above, or add a new operation.'
              : 'Everything saves by itself. Any field can stay empty.';

  List<Widget> _form() => [
        const SizedBox(height: 8),
        KitField(
          label: '1. MR number',
          controller: _mrn,
          autofocus: true,
          hint: 'For example MR-240871',
          capitals: TextCapitalization.characters,
          onChanged: model.typeMrn,
        ),
        if (model.elsewhere)
          const KitCaution(text: 'This MR number is already registered by another surgeon. Ask the consultant if you need access.')
        else if (model.found.isNotEmpty)
          _OldPatient(
            record: model.found.first,
            count: model.found.length,
            onOpen: () => Navigator.of(context).pop(model.found.first),
            onNewOp: model.busy ? null : () => _newOperation(model.found.first),
          )
        else if (model.isNew) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 16),
            child: model.lookupFailed
                ? const KitStatus('Old patients could not be checked', color: C.amberInk, more: 'look in the list first')
                : const KitStatus('New patient', color: C.greenInk, more: 'not found on this tablet'),
          ),
          KitField(
            label: 'Patient name (optional now)',
            controller: _name,
            capitals: TextCapitalization.words,
            onChanged: (v) => model.name = v,
          ),
        ],
        const KitHeading('2. Procedure'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in Fields.procedures) KitPill(p, on: model.procedure == p, onTap: () => model.toggleProcedure(p)),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(
              model.procedure == null ? 'You can choose this later. All sections show until you do.' : Fields.templateNotes[model.procedure]!,
              style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.4)),
        ),
        const KitHeading('3. How will you fill it?'),
        Column(spacing: 12, children: [
          for (final (way, icon, title, note) in const [
            (FillWay.type, Icons.keyboard_outlined, 'Type it in', 'Big fields, number pads, autosave'),
            (FillWay.pages, Icons.photo_camera_outlined, 'Add the patient’s file', 'Camera, photos or PDF, sorted by page type'),
            (FillWay.scan, Icons.document_scanner_outlined, 'Scan printed form', 'Typed forms and reports, read on this tablet'),
            (FillWay.claude, Icons.content_paste_go_outlined, 'Import from Claude', 'For handwritten files, paste Claude’s reply'),
          ])
            KitOption(icon: icon, title: title, note: note, on: model.way == way, onTap: () => model.choose(way)),
        ]),
      ];
}

/// The number is known: open that record, or start another operation of the same patient.
class _OldPatient extends StatelessWidget {
  const _OldPatient({required this.record, required this.count, required this.onOpen, required this.onNewOp});
  final CaseRecord record;
  final int count;
  final VoidCallback onOpen;
  final VoidCallback? onNewOp;

  @override
  Widget build(BuildContext context) {
    final who = [record.name.isEmpty ? 'No name' : record.name, record.data['age'], record.data['sex']].where(filled).join(', ');
    final last = [record.procedure, if (record.surgeryDate.isNotEmpty) 'on ${fmtDate(record.surgeryDate)}'].where(filled).join(' ');
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Material(
          color: const Color(0xFFEFF4FF),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFC7D7FE))),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Already in CardioReg: $who', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink)),
              if (last.isNotEmpty || count > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text([if (last.isNotEmpty) last, if (count > 1) '$count operations on record'].join(', '),
                      style: const TextStyle(fontSize: 13.5, color: C.ink3, height: 1.4)),
                ),
              const SizedBox(height: 14),
              OverflowBar(alignment: MainAxisAlignment.end, spacing: 10, overflowSpacing: 10, overflowAlignment: OverflowBarAlignment.end, children: [
                SoftButton(small: true, label: 'Open record', onPressed: onOpen),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(64, 40), padding: const EdgeInsets.symmetric(horizontal: 18)),
                  onPressed: onNewOp,
                  child: const Text('Add new operation'),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
