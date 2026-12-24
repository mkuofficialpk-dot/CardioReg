import 'package:flutter/material.dart';

import '../data/checks.dart';
import '../domain/domain.dart';
import '../fields.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'record.dart';

/// Data quality for the current group: completeness by section and a list of issues to fix.
class QualityView extends StatefulWidget {
  const QualityView({super.key, required this.person, required this.records, required this.onChanged});
  final Person person;
  final List<CaseRecord> records;
  final VoidCallback onChanged;
  @override
  State<QualityView> createState() => _QualityViewState();
}

class _QualityViewState extends State<QualityView> {
  String kind = 'odd';

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final pad = EdgeInsets.symmetric(horizontal: phone ? 16 : 32);
    final recs = widget.records;
    final issues = <(CaseRecord, Issue)>[for (final r in recs) for (final i in recordIssues(r)) (r, i)];
    final count = {for (final k in ['odd', 'missing', 'unchecked']) k: issues.where((e) => e.$2.kind == k).length};
    final shown = issues.where((e) => e.$2.kind == kind).toList();

    // Completeness by section (only sections that apply to each record).
    final secs = <(String, int)>[];
    var f = 0, t = 0;
    for (final s in Fields.sections) {
      var sf = 0, st = 0;
      for (final r in recs) {
        final p = r.progress(s);
        if (!r.applies(s)) continue;
        sf += p.filled;
        st += p.total;
      }
      if (st == 0) continue;
      f += sf;
      t += st;
      secs.add((s.title, (sf * 100 / st).round()));
    }
    String opt(String k) => '${const {'odd': 'Unusual', 'missing': 'Missing', 'unchecked': 'Unchecked'}[k]} · ${count[k]}';

    return ListView(padding: EdgeInsets.only(bottom: 28 + MediaQuery.paddingOf(context).bottom), children: [
      Padding(
        padding: pad,
        child: Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(t == 0 ? '—' : '${(f * 100 / t).round()}%',
                  style: const TextStyle(fontSize: 40, height: 1, fontWeight: FontWeight.w700, fontFeatures: tabular)),
              const SizedBox(width: 10),
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text('complete', style: TextStyle(fontSize: 16, color: C.ink3)),
              ),
            ]),
            const SizedBox(height: 4),
            Text('${recs.length} patients in this group · only sections that apply to each procedure count',
                style: const TextStyle(fontSize: 13, color: C.ink3)),
            const SizedBox(height: 14),
            for (final s in secs) ...[
              Row(children: [
                Expanded(child: Text(s.$1, style: const TextStyle(fontSize: 14, color: C.ink2))),
                Text('${s.$2}%', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, fontFeatures: tabular)),
              ]),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: s.$2 / 100,
                  minHeight: 7,
                  backgroundColor: C.divider,
                  color: s.$2 >= 90 ? C.green : s.$2 >= 70 ? C.amber : C.red,
                ),
              ),
              const SizedBox(height: 10),
            ],
          ]),
        ),
      ),
      const SizedBox(height: 16),
      Padding(
        padding: pad,
        child: Segmented(
          options: [opt('odd'), opt('missing'), opt('unchecked')],
          value: opt(kind),
          clearable: false,
          expand: true,
          onChanged: (v) => setState(() => kind = v!.startsWith('Unusual') ? 'odd' : v.startsWith('Missing') ? 'missing' : 'unchecked'),
        ),
      ),
      Padding(
        padding: pad.copyWith(top: 8),
        child: Text(
          switch (kind) {
            'odd' => 'Values outside the usual range or that contradict each other (e.g. clamp longer than bypass).',
            'missing' => 'Fields research needs on every operation: EuroSCORE II inputs, LVEF, creatinine and the outcome.',
            _ => 'Values filled by scan or import that nobody has confirmed yet.',
          },
          style: const TextStyle(fontSize: 13, color: C.ink3, height: 1.4),
        ),
      ),
      const SizedBox(height: 8),
      if (shown.isEmpty)
        const Padding(
          padding: EdgeInsets.all(28),
          child: Column(children: [
            Icon(Icons.verified_outlined, size: 40, color: C.green),
            SizedBox(height: 10),
            Text('Nothing to fix here.', style: TextStyle(fontSize: 16, color: C.ink2)),
          ]),
        ),
      for (final (r, i) in shown.take(300))
        Padding(
          padding: pad.copyWith(bottom: 8),
          child: Material(
            color: C.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.border)),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => RecordScreen(record: r, person: widget.person, startSection: Fields.byKey[i.key]?.section ?? (i.key == '_icu' ? 'icu' : null))));
                widget.onChanged();
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i.kind == 'odd' ? C.red : i.kind == 'unchecked' ? const Color(0xFFD97706) : const Color(0xFF98A2B3)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(i.message, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text([r.name.isEmpty ? 'No name' : r.name, r.mrn].where((e) => e.isNotEmpty).join(' · '),
                          style: const TextStyle(fontSize: 13, color: C.ink3)),
                    ]),
                  ),
                  const Text('Fix', style: TextStyle(color: C.blue, fontWeight: FontWeight.w600)),
                  const Icon(Icons.chevron_right, color: C.blue),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}
