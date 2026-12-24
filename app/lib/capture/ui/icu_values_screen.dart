// The ICU flow sheet after reading: what needs a look first, then the app's own ICU grid (hours as columns, the
// same rows, events, labs and fluids as the record), where each hour is checked. Design v4 screens 34-35.

import 'package:flutter/material.dart';

import '../../screens/icu_panel.dart';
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

class IcuValuesScreen extends StatelessWidget {
  const IcuValuesScreen({super.key, required this.controller, this.section = CaptureSection.icu});
  final CaptureController controller;
  final CaptureSection section;

  CaptureController get c => controller;

  static List<Map<String, Object?>> _rows(Map<String, Object?> icu, String list) =>
      [for (final r in (icu[list] as List? ?? const [])) if (r is Map) r.cast<String, Object?>()];

  /// A flagged row that is not confirmed yet.
  static bool _open(Map<String, Object?> icu, IcuFlag f) {
    final key = f.list == 'fluids' ? '${f.row['date']}|${f.row['shift']}' : '${f.row['t']}';
    for (final r in _rows(icu, f.list)) {
      final rk = f.list == 'fluids' ? '${r['date']}|${r['shift']}' : '${r['t']}';
      if (rk.replaceFirst('T', ' ') == key.replaceFirst('T', ' ')) return r['ok'] == false;
    }
    return false;
  }

  /// Confirms every unchecked row except the ones flagged red (those need their own look).
  Map<String, Object?> _confirmAll(Map<String, Object?> icu, List<IcuFlag> red) {
    final out = {...icu};
    out.remove('arrival_ok');
    for (final list in const ['readings', 'events', 'labs', 'fluids']) {
      out[list] = [
        for (final r in _rows(icu, list))
          red.any((f) => f.list == list && _open({list: [r]}, f)) ? r : {...r, 'ok': true},
      ];
    }
    return out;
  }

  int _unchecked(Map<String, Object?> icu) {
    var n = icu['arrival_ok'] == false ? 1 : 0;
    for (final list in const ['readings', 'events', 'labs', 'fluids']) {
      n += _rows(icu, list).where((r) => r['ok'] == false).length;
    }
    return n;
  }

  void _flag(BuildContext context, IcuFlag f) {
    final read = c.readOf(section);
    final pageId = f.page != null && read != null && f.page! >= 1 && f.page! <= read.readPageIds.length
        ? read.readPageIds[f.page! - 1]
        : null;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (d) => CaptureTheme(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(f.time.replaceFirst('T', ' '), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 12),
            if (pageId != null) ...[
              SourceCrop(controller: c, pageId: pageId, box: f.box),
              const SizedBox(height: 8),
              Text('Photo ${f.page}', style: const TextStyle(fontSize: 13, color: C.ink3)),
            ],
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: C.redSoft, borderRadius: BorderRadius.circular(CaptureTokens.rChip)),
              child: Text('Look at this: ${f.reasons.isEmpty ? 'the reader flagged this row' : f.reasons.join('; ')}.',
                  style: const TextStyle(fontSize: 14, color: C.red, height: 1.4)),
            ),
            const SizedBox(height: 12),
            const Text('Fix or confirm it in the grid: tap its column (or row) to open it.',
                style: TextStyle(fontSize: 14, color: C.ink2, height: 1.4)),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Go to the grid')),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final result = c.resultOf(section);
            final icu = c.icuOf(section);
            final state = c.stateOf(section);
            final photos = c.readOf(section)?.readPageIds.length ?? 0;
            final hours = icu == null ? 0 : _rows(icu, 'readings').length;
            final flags = icu == null ? const <IcuFlag>[] : [for (final f in result?.icuFlags ?? const <IcuFlag>[]) if (_open(icu, f)) f];
            final unchecked = icu == null ? 0 : _unchecked(icu);
            final bulk = unchecked - flags.length;
            final fresh = c.newPagesIn(section);
            final sub = state == ReadState.reading
                ? 'Reading new pages'
                : 'Read from ${photos == 1 ? '1 photo' : '$photos photos'}, ${hours == 1 ? '1 hour' : '$hours hours'}';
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
                      if (v == 'pages') {
                        Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => SectionScreen(controller: c, section: section, showPages: true)));
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                          value: 'pages', height: 52, child: Text('Pages (${c.pagesIn(section).length}), add or retake')),
                    ],
                  ),
                ],
              ),
              body: SafeArea(
                bottom: false,
                child: ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [
                  if (fresh.isNotEmpty && state != ReadState.reading && state != ReadState.waiting)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TonalButton(
                        label: 'Read ${fresh.length == 1 ? '1 new page' : '${fresh.length} new pages'}',
                        onPressed: () => readWithCheck(context, c, [section]),
                      ),
                    ),
                  for (final u in result?.unreadable ?? const <Unreadable>[])
                    if (u.page case final photo? when u.key == null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                        child: Text('Could not read: ${u.what.toLowerCase()}, photo $photo',
                            style: const TextStyle(fontSize: 14, color: C.red, height: 1.4)),
                      ),
                  if (flags.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                      child: Text('Look at these first (${flags.length})',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.ink2)),
                    ),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(CaptureTokens.rCard),
                      child: Column(children: [
                        for (final (i, f) in flags.indexed) ...[
                          if (i > 0) const Divider(height: 1, thickness: 1, color: C.divider),
                          Material(
                            color: C.surface,
                            child: ListTile(
                              minTileHeight: 60,
                              title: Text(f.time.replaceFirst('T', ' '),
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
                              subtitle: Text(
                                [if (f.page != null) 'photo ${f.page}', ...f.reasons].join(' · '),
                                style: const TextStyle(fontSize: 13, color: C.ink3),
                              ),
                              trailing: const Icon(Icons.chevron_right, color: C.ink4),
                              onTap: () => _flag(context, f),
                            ),
                          ),
                        ],
                      ]),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (icu == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 24),
                      child: Text('The reader found no ICU rows on these pages.',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink3)),
                    )
                  else
                    IcuPanel(data: {'_icu': icu}, onChanged: (v) => c.setIcu(section, v), showConfirmAll: false),
                ]),
              ),
              bottomNavigationBar: BottomActions(children: [
                if (bulk > 0 && icu != null)
                  FilledButton(
                    onPressed: () => c.setIcu(section, _confirmAll(icu, flags)),
                    child: Text('I checked all $bulk — confirm'),
                  )
                else
                  FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to Pages')),
                if (flags.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('Red values need their own tap first',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.ink3)),
                ],
              ]),
            );
          },
        ),
      );
}
