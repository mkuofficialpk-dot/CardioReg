// A read section's values for the doctor to check (any section except ICU). Red values come first and need their
// own tap; amber ones can be confirmed together. Design v4 screens 36, 36b, 36c and 38.

import 'package:flutter/material.dart';

import '../../fields.dart';
import '../../theme.dart';
import '../model/capture_section.dart';
import '../model/section_read.dart';
import '../reading/read_result.dart';
import '../session/capture_controller.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';
import 'read_flow.dart';
import 'section_screen.dart';
import 'value_sheet.dart';
import 'widgets.dart';

class ValuesScreen extends StatelessWidget {
  const ValuesScreen({super.key, required this.controller, required this.section});
  final CaptureController controller;
  final CaptureSection section;

  CaptureController get c => controller;

  void _open(BuildContext context, String key, {int? row, bool newRow = false}) =>
      openValueSheet(context, controller: c, section: section, key: key, row: row, newRow: newRow);

  void _pages(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => SectionScreen(controller: c, section: section, showPages: true)));

  Future<void> _readAgain(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => CaptureTheme(
        child: AlertDialog(
          title: const Text('Read this section again?'),
          content: const SizedBox(
            width: 420,
            child: Text('All its pages are read again from the start. Values you changed or confirmed here are cleared.',
                style: TextStyle(fontSize: 14, color: C.ink3, height: 1.45)),
          ),
          actions: [
            TonalButton(label: 'Cancel', onPressed: () => Navigator.pop(d, false)),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Read again')),
          ],
        ),
      ),
    );
    if (ok == true) await c.readAgain(section);
  }

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final result = c.resultOf(section);
            final state = c.stateOf(section);
            final values = c.valuesOf(section);
            final confirmed = c.confirmedOf(section);
            final photos = c.readOf(section)?.readPageIds.length ?? 0;
            final sub = state == ReadState.reading || state == ReadState.waiting
                ? (state == ReadState.reading ? 'Reading new pages' : 'New pages waiting to be read')
                : '${values.length == 1 ? '1 value' : '${values.length} values'} from ${photos == 1 ? '1 photo' : '$photos photos'}';

            final fields = {for (final k in values.keys) k: Fields.byKey[k]};
            String status(String k) {
              if (confirmed.contains(k)) return 'confirmed';
              final ev = result?.evidenceFor(k) ?? ValueEvidence.none;
              return ev.status == Evidence.red ? 'red' : 'amber';
            }

            final order = result?.keys ?? values.keys.toList();
            final ordered = [
              ...order.where(values.containsKey),
              ...values.keys.where((k) => !order.contains(k)),
            ];
            final lists = [for (final k in ordered) if (fields[k]?.type == 'l') k];
            final texts = [for (final k in ordered) if (fields[k]?.type == 'ta') k];
            final plain = [for (final k in ordered) if (fields[k]?.type != 'l' && fields[k]?.type != 'ta') k];
            final red = [for (final k in plain) if (status(k) == 'red') k];
            final amber = [for (final k in plain) if (status(k) == 'amber') k];
            final done = [for (final k in plain) if (status(k) == 'confirmed') k];
            final unreadable = [
              for (final u in result?.unreadable ?? const <Unreadable>[])
                if (u.key == null || !values.containsKey(u.key)) u,
            ];
            final bulk = [
              ...amber,
              for (final k in [...lists, ...texts]) if (status(k) == 'amber') k,
            ];
            final redAll = [
              ...red,
              for (final k in [...lists, ...texts]) if (status(k) == 'red') k,
            ];
            final fresh = c.newPagesIn(section);

            return Scaffold(
              backgroundColor: C.bg,
              appBar: AppBar(
                backgroundColor: C.bg,
                surfaceTintColor: Colors.transparent,
                titleSpacing: 0,
                title: TitleWithSub(section.title, sub),
                actions: [
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_vert),
                    onSelected: (v) {
                      if (v == 'pages') _pages(context);
                      if (v == 'again') _readAgain(context);
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                          value: 'pages', height: 52, child: Text('Pages (${c.pagesIn(section).length}), add or retake')),
                      const PopupMenuItem(value: 'again', height: 52, child: Text('Read this section again')),
                    ],
                  ),
                ],
              ),
              body: SafeArea(
                bottom: false,
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
                  for (final w in result?.warnings ?? const <String>[]) _Note(icon: Icons.info_outline, text: w),
                  if (fresh.isNotEmpty && state != ReadState.reading && state != ReadState.waiting)
                    _NewPages(
                      count: fresh.length,
                      onRead: () => readWithCheck(context, c, [section]),
                      onShow: () => _pages(context),
                    ),
                  if (c.readOf(section)?.failureText case final f? when state == ReadState.read && fresh.isNotEmpty)
                    _Note(icon: Icons.error_outline, text: 'The new pages could not be read: $f.'),
                  if (red.isNotEmpty) ...[
                    _Heading('Look at these first (${red.length})'),
                    _Group([for (final k in red) _valueRow(context, k, fields[k], result, confirmed)]),
                  ],
                  if (unreadable.isNotEmpty) ...[
                    _Heading('Could not read (${unreadable.length})'),
                    _Group([
                      for (final u in unreadable)
                        _Row(
                          title: u.key == null ? u.what : (Fields.byKey[u.key]?.label ?? u.what),
                          sub: [if (u.page != null) 'Photo ${u.page}', if (u.key != null) u.what].join(', '),
                          trailing: u.key == null
                              ? null
                              : SizedBox(
                                  width: 96, child: TonalButton(label: 'Type it', onPressed: () => _open(context, u.key!))),
                        ),
                    ]),
                  ],
                  for (final k in lists) ...[
                    _Heading('${fields[k]?.label ?? k} (${(values[k] as List?)?.length ?? 0})'),
                    _Group([
                      for (final (i, row) in ((values[k] as List?) ?? const []).indexed)
                        _Row(
                          title: k == 'graft_list' && row is Map
                              ? '${row['conduit'] ?? '?'} → ${row['target'] ?? '?'}'
                              : (row is Map ? row.values.where((v) => v != null).join(', ') : '$row'),
                          sub: row is Map && k == 'graft_list' ? '${row['config'] ?? ''}' : null,
                          value: k == 'graft_list' ? 'Graft ${i + 1}' : 'Row ${i + 1}',
                          chip: StatusChip(
                              evidence: result?.evidenceFor(k) ?? ValueEvidence.none, confirmed: confirmed.contains(k)),
                          onTap: () => _open(context, k, row: i),
                        ),
                    ]),
                    _AddRow(
                      label: k == 'graft_list' ? 'Add a graft the reader missed' : 'Add a row the reader missed',
                      onTap: () => _open(context, k, newRow: true),
                    ),
                  ],
                  if (amber.isNotEmpty) ...[
                    _Heading('Still to check (${amber.length})'),
                    _Group([for (final k in amber) _valueRow(context, k, fields[k], result, confirmed)]),
                  ],
                  if (texts.isNotEmpty) ...[
                    _Heading('Text, copied as written (${texts.length})'),
                    _Group([
                      for (final k in texts)
                        _Row(
                          title: fields[k]?.label ?? k,
                          chip: StatusChip(
                              evidence: result?.evidenceFor(k) ?? ValueEvidence.none, confirmed: confirmed.contains(k)),
                          body: '“${values[k]}”',
                          onTap: () => _open(context, k),
                        ),
                    ]),
                  ],
                  if (done.isNotEmpty) ...[
                    _Heading('Confirmed (${done.length})'),
                    _Group([for (final k in done) _valueRow(context, k, fields[k], result, confirmed)]),
                  ],
                  if (values.isEmpty && unreadable.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 24),
                      child: Text('The reader found no values on these pages.',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink3)),
                    ),
                ]),
              ),
              bottomNavigationBar: BottomActions(children: [
                if (bulk.isNotEmpty)
                  FilledButton(
                    onPressed: () => c.confirm(section, bulk),
                    child: Text('I checked all ${bulk.length} — confirm all'),
                  )
                else
                  FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to Pages')),
                if (redAll.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('Red values need their own tap first',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.ink3)),
                ],
              ]),
            );
          },
        ),
      );

  Widget _valueRow(BuildContext context, String k, FieldDef? f, ReadResult? result, Set<String> confirmed) {
    final ev = result?.evidenceFor(k) ?? ValueEvidence.none;
    final src = ev.sources.firstOrNull;
    final bits = <String>[
      if (src?.asWritten != null) 'Found: “${src!.asWritten}”',
      if (src != null) 'photo ${src.page}',
      if (ev.status == Evidence.red && !confirmed.contains(k)) ...ev.reasons,
    ];
    return _Row(
      title: f?.label ?? k,
      sub: bits.isEmpty ? null : bits.join(' · '),
      value: showValue(f, c.valuesOf(section)[k]),
      chip: StatusChip(evidence: ev, confirmed: confirmed.contains(k)),
      onTap: () => _open(context, k),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink2)),
      );
}

class _Group extends StatelessWidget {
  const _Group(this.rows);
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(CaptureTokens.rCard),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, color: C.divider),
            rows[i],
          ],
        ]),
      );
}

class _Row extends StatelessWidget {
  const _Row({required this.title, this.sub, this.value, this.chip, this.body, this.trailing, this.onTap});
  final String title;
  final String? sub, value, body;
  final Widget? chip, trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: C.surface,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                    if (sub != null && sub!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(sub!, style: const TextStyle(fontSize: 13, color: C.ink3, height: 1.35)),
                    ],
                    if (body != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: C.muted, borderRadius: BorderRadius.circular(CaptureTokens.rChip)),
                        child: Text(body!, style: const TextStyle(fontSize: 14, color: C.ink2, height: 1.4)),
                      ),
                    ],
                  ]),
                ),
                const SizedBox(width: 12),
                if (trailing != null)
                  trailing!
                else
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    if (value != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 140),
                        child: Text(value!,
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                      ),
                    if (chip != null) ...[const SizedBox(height: 4), chip!],
                  ]),
                if (onTap != null && trailing == null)
                  const Padding(padding: EdgeInsets.only(left: 4, top: 2), child: Icon(Icons.chevron_right, color: C.ink4)),
              ]),
            ),
          ),
        ),
      );
}

class _AddRow extends StatelessWidget {
  const _AddRow({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(onPressed: onTap, icon: const Icon(Icons.add), label: Text(label)),
      );
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 18, color: C.ink3)),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14, color: C.ink2, height: 1.4))),
        ]),
      );
}

/// Screen 38: pages were added after the section was read.
class _NewPages extends StatelessWidget {
  const _NewPages({required this.count, required this.onRead, required this.onShow});
  final int count;
  final VoidCallback onRead, onShow;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: C.blueSoft,
          borderRadius: BorderRadius.circular(CaptureTokens.rCard),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            '${count == 1 ? '1 page was' : '$count pages were'} added after this section was read. '
            'Read ${count == 1 ? 'it' : 'them'} to add ${count == 1 ? 'its' : 'their'} values; the other values stay as they are.',
            style: const TextStyle(fontSize: 14, color: C.ink, height: 1.4),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: FilledButton(onPressed: onRead, child: Text('Read ${count == 1 ? '1 new page' : '$count new pages'}'))),
            const SizedBox(width: 8),
            TextButton(onPressed: onShow, child: const Text('See pages')),
          ]),
        ]),
      );
}
