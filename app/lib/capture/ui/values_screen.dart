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
import 'read_flow.dart';
import 'section_screen.dart';
import 'sheets.dart';
import 'value_rows.dart';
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
    final ok = await ask(
      context,
      title: 'Read this section again?',
      text: 'All its pages are read again from the start. Values you changed or confirmed here are cleared.',
      no: 'Cancel',
      yes: 'Read again',
    );
    if (ok != true || !context.mounted || !await coversChecked(context, c, [section], again: true)) return;
    await c.readAgain(section);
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
              appBar: CaptureBar(
                title: section.title,
                sub: sub,
                actions: [
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_vert),
                    onSelected: (v) {
                      if (v == 'pages') _pages(context);
                      if (v == 'again') _readAgain(context);
                    },
                    itemBuilder: (_) => [
                      menuItem('pages', Icons.photo_library_outlined, 'Pages (${c.pagesIn(section).length}), add or retake'),
                      menuItem('again', Icons.refresh, 'Read this section again'),
                    ],
                  ),
                ],
              ),
              body: SafeArea(
                bottom: false,
                child: LayoutBuilder(
                  builder: (context, box) => ListView(padding: EdgeInsets.fromLTRB(sideOf(box.maxWidth), 4, sideOf(box.maxWidth), listEnd), children: [
                  for (final w in result?.warnings ?? const <String>[]) QuietNote(Icons.info_outline, w),
                  if (fresh.isNotEmpty && state != ReadState.reading && state != ReadState.waiting)
                    _NewPages(
                      count: fresh.length,
                      onRead: () => readWithCheck(context, c, [section]),
                      onShow: () => _pages(context),
                    ),
                  if (c.readOf(section)?.failureText case final f? when state == ReadState.read && fresh.isNotEmpty)
                    QuietNote(Icons.error_outline, 'The new pages could not be read: $f.'),
                  if (red.isNotEmpty) ...[
                    ValueHeading('Look at these first (${red.length})'),
                    KitGroup(children: [for (final k in red) _valueRow(context, k, fields[k], result, confirmed)]),
                  ],
                  if (unreadable.isNotEmpty) ...[
                    ValueHeading('Could not read (${unreadable.length})'),
                    KitGroup(children: [
                      for (final u in unreadable)
                        ValueRow(
                          title: u.key == null ? u.what : (Fields.byKey[u.key]?.label ?? u.what),
                          sub: [if (u.page != null) 'Photo ${u.page}', if (u.key != null) u.what].join(', '),
                          action: u.key == null ? null : SoftButton(small: true, label: 'Type it', onPressed: () => _open(context, u.key!)),
                        ),
                    ]),
                  ],
                  for (final k in lists) ...[
                    ValueHeading('${fields[k]?.label ?? k} (${(values[k] as List?)?.length ?? 0})'),
                    KitGroup(children: [
                      for (final (i, row) in ((values[k] as List?) ?? const []).indexed)
                        ValueRow(
                          title: k == 'graft_list' && row is Map
                              ? '${row['conduit'] ?? '?'} → ${row['target'] ?? '?'}'
                              : (row is Map ? row.values.where((v) => v != null).join(', ') : '$row'),
                          sub: row is Map && k == 'graft_list' ? '${row['config'] ?? ''}' : null,
                          value: k == 'graft_list' ? 'Graft ${i + 1}' : 'Row ${i + 1}',
                          status: ValueStatus.of(result?.evidenceFor(k) ?? ValueEvidence.none, confirmed: confirmed.contains(k)),
                          onTap: () => _open(context, k, row: i),
                        ),
                    ]),
                    AddMissed(
                      k == 'graft_list' ? 'Add a graft the reader missed' : 'Add a row the reader missed',
                      onTap: () => _open(context, k, newRow: true),
                    ),
                  ],
                  if (amber.isNotEmpty) ...[
                    ValueHeading('Still to check (${amber.length})'),
                    KitGroup(children: [for (final k in amber) _valueRow(context, k, fields[k], result, confirmed)]),
                  ],
                  if (texts.isNotEmpty) ...[
                    ValueHeading('Text, copied as written (${texts.length})'),
                    KitGroup(children: [
                      for (final k in texts)
                        ValueRow(
                          title: fields[k]?.label ?? k,
                          status: ValueStatus.of(result?.evidenceFor(k) ?? ValueEvidence.none, confirmed: confirmed.contains(k)),
                          quote: '“${values[k]}”',
                          sub: '${_photo(result, k)}tap to fix a word',
                          onTap: () => _open(context, k),
                        ),
                    ]),
                  ],
                  if (done.isNotEmpty) ...[
                    ValueHeading('Confirmed (${done.length})'),
                    KitGroup(children: [for (final k in done) _valueRow(context, k, fields[k], result, confirmed)]),
                  ],
                  if (values.isEmpty && unreadable.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 24),
                      child: Text('The reader found no values on these pages.',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink3)),
                    ),
                ]),
                ),
              ),
              bottomNavigationBar: BottomActions(hint: redAll.isEmpty ? null : 'Red values need their own tap first', children: [
                if (bulk.isNotEmpty)
                  FilledButton(
                    onPressed: () => c.confirm(section, bulk),
                    child: Text('I checked all ${bulk.length} — confirm all', textAlign: TextAlign.center),
                  )
                else
                  FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to Pages')),
              ]),
            );
          },
        ),
      );

  static String _photo(ReadResult? result, String k) {
    final src = result?.evidenceFor(k).sources.firstOrNull;
    return src == null ? '' : 'Photo ${src.page} · ';
  }

  Widget _valueRow(BuildContext context, String k, FieldDef? f, ReadResult? result, Set<String> confirmed) {
    final ev = result?.evidenceFor(k) ?? ValueEvidence.none;
    final src = ev.sources.firstOrNull;
    final bits = <String>[
      if (src?.asWritten != null) 'Found: “${src!.asWritten}”',
      if (src != null) 'photo ${src.page}',
      if (ev.status == Evidence.red && !confirmed.contains(k)) ...ev.reasons,
      if (ev.status == Evidence.green && !confirmed.contains(k)) 'read twice, the same',
    ];
    return ValueRow(
      title: f?.label ?? k,
      sub: bits.isEmpty ? null : bits.join(' · '),
      value: showValue(f, c.valuesOf(section)[k]),
      status: ValueStatus.of(ev, confirmed: confirmed.contains(k)),
      onTap: () => _open(context, k),
    );
  }
}

/// Screen 38: pages were added after the section was read.
class _NewPages extends StatelessWidget {
  const _NewPages({required this.count, required this.onRead, required this.onShow});
  final int count;
  final VoidCallback onRead, onShow;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            '${count == 1 ? '1 page was' : '$count pages were'} added after this section was read. '
            'Read ${count == 1 ? 'it' : 'them'} to add ${count == 1 ? 'its' : 'their'} values; the other values stay as they are.',
            style: const TextStyle(fontSize: 14.5, color: C.ink2, height: 1.45),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 4, children: [
            SoftButton(small: true, label: 'Read ${count == 1 ? '1 new page' : '$count new pages'}', onPressed: onRead),
            TextButton(onPressed: onShow, child: const Text('See pages')),
          ]),
        ]),
      );
}
