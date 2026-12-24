import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../data/prefs.dart';
import '../../data/reports.dart' show niceDate;
import '../../data/share_files.dart';
import '../../domain/domain.dart';
import '../../fields.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show isoDate, toast;
import '../../widgets/kit.dart';
import 'columns_sheet.dart';
import 'exports_model.dart';

/// Export data: what, which operations, with or without names, and the kind of file.
class ExportsScreen extends StatefulWidget {
  const ExportsScreen({super.key, required this.person, this.records, this.groupLabel});
  final Person person;
  final List<CaseRecord>? records; // a filtered group from Explore
  final String? groupLabel;
  @override
  State<ExportsScreen> createState() => _ExportsScreenState();
}

class _ExportsScreenState extends State<ExportsScreen> with UsesServices {
  late final model = ExportsModel(app.patients, app.audit, widget.person,
      group: widget.records, unitName: () async => await Prefs.get('unit_name') ?? '');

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

  Future<void> _export({required bool share}) async {
    try {
      final name = await model.export(share
          ? (bytes, name) async {
              await shareBytes(bytes, name, 'CardioReg export');
              return true;
            }
          : saveBytes);
      if (name != null && !share && mounted) toast(context, 'Saved $name');
    } catch (_) {
      if (mounted) toast(context, 'Could not create the file. Please try again.');
    }
  }

  Future<void> _pickColumns() async {
    final picked = await pickColumns(context, model.columns);
    if (picked != null) model.setColumns(picked);
  }

  Future<void> _pickDate(DateTime? now, ValueChanged<DateTime?> set) async {
    final d = await showDatePicker(
      context: context,
      initialDate: now ?? DateTime.now(),
      firstDate: DateTime(1990),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (d != null) set(d);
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
                KitBar(title: 'Export data', onBack: () => Navigator.pop(context)),
                Expanded(
                  child: model.loading
                      ? const Center(child: CircularProgressIndicator())
                      : model.failed
                          ? Center(
                              child: Column(mainAxisSize: MainAxisSize.min, spacing: 14, children: [
                                const Text('The patients could not be read.', style: TextStyle(fontSize: 15, color: C.ink2)),
                                SoftButton(label: 'Try again', onPressed: model.load),
                              ]),
                            )
                          : KitBody(children: _form()),
                ),
                if (!model.loading && !model.failed) _bottom(),
              ]),
            ),
          ),
        ),
      );

  List<Widget> _form() => [
        const KitHeading('What do you need?'),
        Column(spacing: 12, children: [
          for (final (kind, icon, title, note) in [
            (ExportKind.log, Icons.list_alt, 'Case log', 'One line per operation: patient, procedure, date, surgeon, scores, outcome. For logbooks and audits.'),
            (ExportKind.full, Icons.dataset_outlined, 'Full dataset', 'All ${Fields.byKey.length} fields, one row per operation, and a sheet that explains every column. For research.'),
            (ExportKind.columns, Icons.view_column_outlined, 'Columns I choose', 'Only the fields you pick, for one question or to paste into ChatGPT or Claude.'),
            (
              ExportKind.icu,
              Icons.monitor_heart_outlined,
              'ICU research data',
              'Ventilation, VIS, kidney injury, fluids, and HR, MAP, urine and lactate from 0 to 72 h. Excel adds every hour, event and lab. '
                  '${model.withIcu} of ${model.chosen.length} have an ICU record.'
            ),
          ])
            KitOption(icon: icon, title: title, note: note, on: model.kind == kind, onTap: () => model.choose(kind)),
        ]),
        if (model.kind == ExportKind.columns) ...[
          const SizedBox(height: 12),
          KitGroup(children: [
            KitRow(title: 'Columns', detail: '${model.columns.length} chosen', trailing: rowArrow, onTap: _pickColumns),
          ]),
        ],
        const KitHeading('Which operations'),
        if (model.fixed)
          KitGroup(children: [KitRow(title: 'Filtered group', detail: widget.groupLabel ?? 'From Explore')])
        else
          Wrap(spacing: 8, runSpacing: 8, children: [
            _DatePill('From', model.from, onTap: () => _pickDate(model.from, model.setFrom), onClear: () => model.setFrom(null)),
            _DatePill('To', model.to, onTap: () => _pickDate(model.to, model.setTo), onClear: () => model.setTo(null)),
            KitPill('Only my cases', on: model.onlyMine, onTap: () => model.setOnlyMine(!model.onlyMine)),
          ]),
        const KitHeading('Names'),
        KitGroup(children: [
          MergeSemantics(
            child: KitRow(
              title: 'Hide names and MR numbers',
              detail: model.hideNames ? 'Patients appear as case codes, like C-0001. Safe to share for research.' : 'Names are shown. Keep this file private.',
              trailing: Switch(value: model.hideNames, onChanged: model.setHideNames),
              onTap: () => model.setHideNames(!model.hideNames),
            ),
          ),
        ]),
        const KitHeading('Kind of file'),
        KitSegments(label: 'Kind of file', choices: {for (final f in model.formats) f: f.title}, value: model.format, onChanged: model.setFormat),
      ];

  Widget _bottom() {
    final n = model.chosen.length, off = model.busy || n == 0;
    final columns = model.columnCount;
    return BottomActions(
      centered: true,
      hint: n == 0
          ? 'Change the dates or the cases above.'
          : '$n ${n == 1 ? 'operation' : 'operations'}, ${model.period.toLowerCase()}, ${columns == null ? 'every column explained' : '$columns columns'}. '
              'Every export is written in the audit log.',
      children: [
        FilledButton.icon(
          onPressed: off ? null : () => _export(share: true),
          icon: model.busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
              : const Icon(Icons.share_outlined, size: 20),
          label: Text(n == 0 ? 'No operations match' : 'Share ${model.format.title} file'),
        ),
        if (n > 0) SoftButton(label: 'Save on this device', icon: Icons.download_outlined, onPressed: off ? null : () => _export(share: false)),
      ],
    );
  }
}

/// "From: 1 Oct 2026", with a cross to clear it.
class _DatePill extends StatelessWidget {
  const _DatePill(this.label, this.value, {required this.onTap, required this.onClear});
  final String label;
  final DateTime? value;
  final VoidCallback onTap, onClear;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        KitPill(value == null ? '$label: any' : '$label: ${niceDate(isoDate(value!))}', on: value != null, onTap: onTap),
        if (value != null) IconButton(tooltip: 'Clear $label date', onPressed: onClear, icon: const Icon(Icons.close, size: 20)),
      ]);
}
