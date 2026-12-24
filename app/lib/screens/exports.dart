import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/analysis.dart';
import '../data/export_files.dart';
import '../data/icu.dart' show icuOf;
import '../data/icu_export.dart';
import '../data/filters.dart';
import '../data/reports.dart';
import '../domain/domain.dart';
import '../data/prefs.dart';
import '../app/services.dart';
import '../fields.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Shares bytes through Android's share sheet (WhatsApp, Drive, email…). Old export files are cleaned first.
Future<void> shareBytes(Uint8List bytes, String fileName, String subject) async {
  final dir = Directory('${(await getTemporaryDirectory()).path}/exports');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  final f = File('${dir.path}/$fileName')..writeAsBytesSync(bytes);
  await Share.shareXFiles([XFile(f.path)], subject: subject);
}

/// Saves bytes with Android's "Save to" screen. Returns true when saved.
Future<bool> saveBytes(Uint8List bytes, String fileName) async {
  final path = await FilePicker.platform.saveFile(dialogTitle: 'Save $fileName', fileName: fileName, bytes: bytes);
  return path != null;
}

class ExportsScreen extends StatefulWidget {
  const ExportsScreen({super.key, required this.person, this.records, this.groupLabel});
  final Person person;
  final List<CaseRecord>? records; // a filtered group from Explore
  final String? groupLabel;
  @override
  State<ExportsScreen> createState() => _ExportsScreenState();
}

class _ExportsScreenState extends State<ExportsScreen> with UsesServices {
  List<CaseRecord>? all;
  String type = 'log';
  String format = 'Excel';
  bool hide = false;
  bool mine = false;
  DateTime? from, to;
  bool busy = false;
  List<String> cols = [...defaultVariables];
  bool get fixed => widget.records != null;

  @override
  void initState() {
    super.initState();
    if (fixed) {
      all = widget.records;
      return;
    }
    app.patients.all(widget.person).then((c) {
      if (mounted) setState(() => all = c);
    });
  }

  List<CaseRecord> get chosen {
    final list = all ?? const <CaseRecord>[];
    if (fixed) return [...list]..sort((a, b) => a.surgeryDate.compareTo(b.surgeryDate));
    return list.where((r) {
      if (mine && r.data['surgeon'] != widget.person.name && r.createdBy != widget.person.name) return false;
      final d = DateTime.tryParse(r.surgeryDate);
      if (from != null && (d == null || d.isBefore(from!))) return false;
      if (to != null && (d == null || d.isAfter(to!))) return false;
      return true;
    }).toList()
      ..sort((a, b) => a.surgeryDate.compareTo(b.surgeryDate));
  }

  String get period {
    if (fixed) return 'Filtered group';
    if (from == null && to == null) return 'All dates';
    return '${from == null ? 'Start' : niceDate(isoDate(from!))} – ${to == null ? 'today' : niceDate(isoDate(to!))}';
  }

  String _name(String ext) {
    final n = DateTime.now();
    final kind = type == 'log' ? 'case-log' : type == 'cols' ? 'group' : type == 'icu' ? 'icu' : 'dataset';
    return 'CardioReg-$kind-${isoDate(n)}${hide ? '-anonymous' : ''}.$ext';
  }

  Future<Uint8List> _build() async {
    final recs = chosen;
    final codes = caseCodes(all ?? recs);
    if (type == 'log') {
      final t = caseLog(recs, hideNames: hide, codes: codes);
      if (format == 'CSV') return csvFile(t);
      if (format == 'PDF') {
        return caseLogPdf(t, unit: await Prefs.get('unit_name') ?? '', by: widget.person.name, period: period);
      }
      return excelFile([t]);
    }
    if (type == 'cols') {
      final t = customTable(recs, cols, hideNames: hide, codes: codes);
      return format == 'CSV' ? csvFile(t) : excelFile([t]);
    }
    if (type == 'icu') {
      final tp = icuTimePointsTable(recs, hideNames: hide, codes: codes);
      if (format == 'CSV') return csvFile(tp);
      return excelFile([
        tp,
        icuReadingsTable(recs, hideNames: hide, codes: codes),
        icuEventsTable(recs, hideNames: hide, codes: codes),
        icuLabsTable(recs, hideNames: hide, codes: codes),
      ]);
    }
    final (data, dict) = fullDataset(recs, hideNames: hide, codes: codes);
    return format == 'CSV' ? csvFile(data) : excelFile([data, dict]);
  }

  Future<void> _go({required bool share}) async {
    if (chosen.isEmpty) return;
    setState(() => busy = true);
    try {
      final bytes = await _build();
      final ext = format == 'Excel' ? 'xlsx' : format.toLowerCase();
      final name = _name(ext);
      var done = true;
      if (share) {
        await shareBytes(bytes, name, 'CardioReg export');
      } else {
        done = await saveBytes(bytes, name);
      }
      if (done) {
        await app.audit.add(widget.person, 'export', detail: '${type == 'log' ? 'Case log' : type == 'cols' ? 'Chosen columns' : type == 'icu' ? 'ICU research data' : 'Full dataset'} · $format · ${chosen.length} records · $period${hide ? ' · names hidden' : ''}');
        if (mounted && !share) toast(context, 'Saved $name');
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not create the file. Please try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _chooseCols() async {
    final picked = {...cols};
    final r = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SizedBox(
          height: MediaQuery.sizeOf(c).height * .85,
          child: Column(children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Choose columns', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
            ),
            Expanded(
              child: ListView(children: [
                for (final g in <String, List<String>>{
                  'Groupings': Derived.labels.keys.toList(),
                  for (final s in Fields.sections) s.title: [for (final f in s.fields) f.k],
                }.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                    child: Text(g.key.toUpperCase(),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.ink3, letterSpacing: .5)),
                  ),
                  for (final k in g.value)
                    CheckboxListTile(
                      value: picked.contains(k),
                      onChanged: (v) => set(() => v == true ? picked.add(k) : picked.remove(k)),
                      title: Text(labelOf(k), style: const TextStyle(fontSize: 15)),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                ],
              ]),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Row(children: [
                  TextButton(onPressed: () => set(() => picked..clear()..addAll(defaultVariables)), child: const Text('Reset')),
                  const Spacer(),
                  FilledButton(
                    onPressed: picked.isEmpty
                        ? null
                        : () => Navigator.pop(c, [for (final k in filterableKeys()) if (picked.contains(k)) k]),
                    child: Text('Use ${picked.length}'),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
    if (r != null) setState(() => cols = r);
  }

  Future<void> _pickDate(bool isFrom) async {
    final d = await showDatePicker(
      context: context,
      initialDate: (isFrom ? from : to) ?? DateTime.now(),
      firstDate: DateTime(1990),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (d != null) setState(() => isFrom ? from = d : to = d);
  }

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final n = chosen.length;
    final formats = type == 'log' ? const ['Excel', 'PDF', 'CSV'] : const ['Excel', 'CSV'];
    // (columns and full dataset are data files; PDF is for the printable case log)
    if (!formats.contains(format)) format = 'Excel';
    final colCount = type == 'log' ? (hide ? 16 : 17) : type == 'cols' ? cols.length + (hide ? 1 : 2) : null;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          _Header(title: 'Export data', onClose: () => Navigator.pop(context)),
          Expanded(
            child: all == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(padding: EdgeInsets.all(phone ? 16 : 28), children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 820),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          const _Label('What do you need?'),
                          _TypeCard(
                            title: 'Case log',
                            note: 'One line per operation: MR, name, age, procedure, date, surgeon, scores, outcome. '
                                'For logbooks, audits and anyone asking for evidence.',
                            selected: type == 'log',
                            onTap: () => setState(() {
                              type = 'log';
                              hide = false;
                            }),
                          ),
                          const SizedBox(height: 10),
                          _TypeCard(
                            title: 'Full dataset',
                            note: 'All 225 fields, one row per operation, plus a sheet explaining every column. For research and statistics.',
                            selected: type == 'full',
                            onTap: () => setState(() {
                              type = 'full';
                              hide = true;
                            }),
                          ),
                          const SizedBox(height: 10),
                          _TypeCard(
                            title: 'Columns I choose',
                            note: 'Only the fields you pick — ideal for a focused question or to paste into ChatGPT or Claude.',
                            selected: type == 'cols',
                            onTap: () => setState(() => type = 'cols'),
                          ),
                          const SizedBox(height: 10),
                          _TypeCard(
                            title: 'ICU research data',
                            note: 'One row per patient with ventilation, VIS, AKI, fluid balance and HR / MAP / urine / lactate at '
                                '0, 1, 2, 6, 12, 24, 48 and 72 h. Excel adds every hourly reading, event and lab. '
                                '${chosen.where((r) => icuOf(r.data) != null).length} of ${chosen.length} have an ICU record.',
                            selected: type == 'icu',
                            onTap: () => setState(() {
                              type = 'icu';
                              hide = true;
                            }),
                          ),
                          if (type == 'cols') ...[
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: OutlinedButton.icon(
                                onPressed: _chooseCols,
                                icon: const Icon(Icons.view_column_outlined),
                                label: Text('Columns · ${cols.length}'),
                              ),
                            ),
                          ],
                          if (fixed) ...[
                            const SizedBox(height: 22),
                            const _Label('Group'),
                            Text(widget.groupLabel ?? 'Filtered group', style: const TextStyle(fontSize: 15, color: C.ink2, height: 1.4)),
                          ],
                          if (!fixed) ...[
                          const SizedBox(height: 22),
                          const _Label('Which operations'),
                          Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            _DateChip(label: 'From', value: from, onTap: () => _pickDate(true), onClear: () => setState(() => from = null)),
                            _DateChip(label: 'To', value: to, onTap: () => _pickDate(false), onClear: () => setState(() => to = null)),
                            Pill(label: 'Only my cases', selected: mine, onTap: () => setState(() => mine = !mine)),
                          ]),
                          ],
                          const SizedBox(height: 22),
                          Panel(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: SwitchListTile(
                              value: hide,
                              onChanged: (v) => setState(() => hide = v),
                              title: const Text('Hide names and MR numbers', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                              subtitle: Text(
                                  hide
                                      ? 'Patients appear as case codes (C-0001…). Safe to share for research.'
                                      : 'Names are shown. Keep this file private.',
                                  style: const TextStyle(fontSize: 14, color: C.ink3)),
                            ),
                          ),
                          const SizedBox(height: 22),
                          const _Label('Format'),
                          Segmented(options: formats, value: format, clearable: false, onChanged: (v) => setState(() => format = v!)),
                          const SizedBox(height: 26),
                          Panel(
                            child: Row(children: [
                              const Icon(Icons.description_outlined, color: C.blue),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text('$n ${n == 1 ? 'operation' : 'operations'}',
                                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                                  Text(
                                      [
                                        period,
                                        if (colCount != null) '$colCount columns' else 'all fields + dictionary',
                                      ].join(' · '),
                                      style: const TextStyle(fontSize: 14, color: C.ink3)),
                                ]),
                              ),
                            ]),
                          ),
                          const SizedBox(height: 8),
                          const Text('Every export is recorded in the audit log.', style: TextStyle(fontSize: 13, color: C.ink3)),
                        ]),
                      ),
                    ),
                  ]),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            decoration: const BoxDecoration(color: C.surface, border: Border(top: BorderSide(color: C.border))),
            child: Row(children: [
              Expanded(
                child: SizedBox(
                  height: 56,
                  child: OutlinedButton.icon(
                    onPressed: busy || n == 0 ? null : () => _go(share: false),
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Save'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 56,
                  child: FilledButton.icon(
                    onPressed: busy || n == 0 ? null : () => _go(share: true),
                    icon: busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                        : const Icon(Icons.share_outlined),
                    label: Text(n == 0 ? 'No operations match' : 'Share $format file'),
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

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.onClose});
  final String title;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) => Container(
        height: 72,
        padding: const EdgeInsets.only(left: 12, right: 20),
        decoration: const BoxDecoration(color: C.surface, border: Border(bottom: BorderSide(color: C.border))),
        child: Row(children: [
          IconButton(
              tooltip: 'Close',
              style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
              onPressed: onClose,
              icon: const Icon(Icons.close)),
          const SizedBox(width: 8),
          Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        ]),
      );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      );
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({required this.title, required this.note, required this.selected, required this.onTap});
  final String title, note;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? C.blueSoft : C.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: selected ? C.blue : C.borderStrong, width: selected ? 2 : 1)),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? C.blue : C.ink4),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(note, style: const TextStyle(fontSize: 14, color: C.ink3, height: 1.4)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _DateChip extends StatelessWidget {
  const _DateChip({required this.label, required this.value, required this.onTap, required this.onClear});
  final String label;
  final DateTime? value;
  final VoidCallback onTap, onClear;
  @override
  Widget build(BuildContext context) => Material(
        color: C.surface,
        shape: StadiumBorder(side: BorderSide(color: value == null ? C.borderStrong : C.blue)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: EdgeInsets.only(left: 16, right: value == null ? 16 : 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.calendar_today_outlined, size: 18, color: C.ink3),
              const SizedBox(width: 8),
              Text(value == null ? '$label: any' : '$label: ${niceDate(isoDate(value!))}',
                  style: TextStyle(fontSize: 15, color: value == null ? C.ink2 : C.blueDark, fontWeight: FontWeight.w500)),
              if (value != null)
                IconButton(
                  tooltip: 'Clear $label date',
                  visualDensity: VisualDensity.compact,
                  onPressed: onClear,
                  icon: const Icon(Icons.close, size: 18),
                ),
            ]),
          ),
        ),
      );
}
