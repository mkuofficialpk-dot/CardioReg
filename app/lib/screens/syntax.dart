import 'package:flutter/material.dart';

import '../calc/scores.dart' as calc;
import '../calc/syntax.dart';
import '../domain/domain.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// SYNTAX score builder. With a [record] it opens that patient's lesions and can save the score back.
class SyntaxScreen extends StatefulWidget {
  const SyntaxScreen({super.key, required this.person, this.record, this.onSave});
  final Person person;
  final CaseRecord? record;
  final void Function(double score, List<Map<String, Object?>> lesions, bool leftDominant, int diffuse)? onSave;
  @override
  State<SyntaxScreen> createState() => _SyntaxScreenState();
}

class _SyntaxScreenState extends State<SyntaxScreen> {
  late bool left = widget.record?.data['dominance'] == 'Left';
  late List<Lesion> lesions = _load();
  int? sel;
  late int diffuse = (calc.toNum(widget.record?.data['syntax_diffuse']) ?? 0).toInt();

  List<Lesion> _load() {
    final raw = widget.record?.data['syntax'];
    if (raw is List) return raw.whereType<Map>().map(Lesion.fromJson).toList();
    return [];
  }

  double get total => syntaxTotal(lesions, leftDominant: left, diffuseSegments: diffuse);

  void _tapSegment(String id) {
    setState(() {
      if (sel != null && sel! < lesions.length) {
        final l = lesions[sel!];
        if (l.segs.contains(id)) {
          l.segs.remove(id);
        } else {
          l.segs.add(id);
        }
        if (l.segs.isEmpty) {
          lesions.removeAt(sel!);
          sel = null;
        }
      } else {
        lesions.add(Lesion(segs: [id]));
        sel = lesions.length - 1;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final inRecord = widget.record != null;
    final body = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(width: 320, child: _segmentsPanel()),
      const SizedBox(width: 18),
      Expanded(child: _lesionsPanel()),
      const SizedBox(width: 18),
      SizedBox(width: 260, child: _resultPanel(inRecord)),
    ]);
    final phone = isPhone(context);
    final content = Padding(
      padding: phone ? const EdgeInsets.fromLTRB(16, 16, 16, 12) : const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (inRecord)
            IconButton(
                tooltip: 'Back to record',
                style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back)),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('SYNTAX score', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
              const SizedBox(height: 4),
              Text(
                  inRecord
                      ? '${widget.record!.name.isEmpty ? 'This patient' : widget.record!.name} · ${widget.record!.mrn}'
                      : 'Quick calculator · not linked to a patient',
                  style: const TextStyle(fontSize: 14, color: C.ink3)),
            ]),
          ),
        ]),
        const SizedBox(height: 18),
        Expanded(
          child: phone
              ? ListView(children: [
                  SizedBox(height: 560, child: _segmentsPanel()),
                  const SizedBox(height: 16),
                  _resultPanelShrink(inRecord),
                  const SizedBox(height: 16),
                  ..._lesionsList(),
                ])
              : body,
        ),
      ]),
    );
    return inRecord ? Scaffold(body: SafeArea(child: content)) : content;
  }

  Widget _segmentsPanel() => Panel(
        child: ListView(children: [
          const Text('Dominance', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Segmented(
              options: const ['Right', 'Left'],
              value: left ? 'Left' : 'Right',
              clearable: false,
              expand: true,
              onChanged: (v) => setState(() => left = v == 'Left')),
          const SizedBox(height: 16),
          const Text('Segments', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
              sel == null
                  ? 'Tap a segment to start a new lesion'
                  : 'Tap segments to add them to lesion ${sel! + 1}. Tap the lesion again to finish.',
              style: const TextStyle(fontSize: 13, color: C.ink3, height: 1.35)),
          for (final g in vesselGroups.entries) ...[
            const SizedBox(height: 14),
            Text(g.key, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink3)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final id in g.value)
                if (segmentById[id]!.weight(left) != null) _segButton(id),
            ]),
          ],
        ]),
      );

  Widget _segButton(String id) {
    final s = segmentById[id]!;
    final inSel = sel != null && sel! < lesions.length && lesions[sel!].segs.contains(id);
    final any = lesions.any((l) => l.segs.contains(id));
    final bg = inSel ? C.blue : any ? C.blueSoft : C.surface;
    final fg = inSel ? Colors.white : any ? C.blueDark : C.ink2;
    return Tooltip(
      message: '${s.name} · weight ${s.weight(left)}',
      child: Semantics(
        label: 'Segment $id, ${s.name}, weight ${s.weight(left)}${any ? ', has lesion' : ''}',
        button: true,
        selected: inSel,
        excludeSemantics: true,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: any || inSel ? C.blue : C.borderStrong, width: any || inSel ? 2 : 1)),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _tapSegment(id),
            child: Container(
              constraints: const BoxConstraints(minWidth: 52, minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              child: Text(id,
                  style: TextStyle(color: fg, fontSize: 15, fontWeight: any ? FontWeight.w700 : FontWeight.w500, fontFeatures: tabular)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _lesionsPanel() => ListView(children: _lesionsList());

  Widget _resultPanelShrink(bool inRecord) => _resultPanel(inRecord, shrink: true);

  List<Widget> _lesionsList() => [
        Row(children: [
          const Expanded(child: Text('Lesions', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          OutlinedButton.icon(
            onPressed: () => setState(() => sel = null),
            icon: const Icon(Icons.add, size: 20),
            label: const Text('New lesion'),
          ),
        ]),
        const SizedBox(height: 12),
        if (lesions.isEmpty)
          const Panel(
            child: Text('No lesions yet. Tap a coronary segment on the left to add the first one.',
                style: TextStyle(fontSize: 15, color: C.ink3, height: 1.4)),
          ),
        for (var i = 0; i < lesions.length; i++) ...[_lesionCard(i), const SizedBox(height: 12)],
      ];

  Widget _lesionCard(int i) {
    final l = lesions[i];
    final open = sel == i;
    final sc = l.score(left);
    final names = l.segs.map((id) => '${segmentById[id]?.name ?? id} ($id)').join(', ');
    return Container(
      decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: open ? C.blue : C.border, width: open ? 2 : 1)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => sel = open ? null : i),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: C.blueSoft, borderRadius: BorderRadius.circular(10)),
                child: Text('${i + 1}', style: const TextStyle(color: C.blueDark, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(names, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final t in l.describe())
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: C.muted, borderRadius: BorderRadius.circular(8)),
                        child: Text(t, style: const TextStyle(fontSize: 13, color: C.ink2)),
                      ),
                  ]),
                  const SizedBox(height: 6),
                  Text('Base ${_n(sc.base)} + features ${_n(sc.extra)}',
                      style: const TextStyle(fontSize: 13, color: C.ink4, fontFeatures: tabular)),
                ]),
              ),
              Text(_n(sc.total), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, fontFeatures: tabular)),
            ]),
          ),
        ),
        if (open) ...[const Divider(height: 1), _editor(l)],
      ]),
    );
  }

  Widget _editor(Lesion l) {
    Widget toggle(String label, bool v, void Function(bool) set) =>
        Pill(label: label, selected: v, onTap: () => setState(() => set(!v)));
    Widget group(String title, List<Widget> kids) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink3)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: kids),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        group('Lesion type', [
          Segmented(
              options: const ['50–99% stenosis', 'Total occlusion'],
              value: l.totalOcclusion ? 'Total occlusion' : '50–99% stenosis',
              clearable: false,
              onChanged: (v) => setState(() => l.totalOcclusion = v == 'Total occlusion')),
        ]),
        if (l.totalOcclusion)
          group('Total occlusion details', [
            toggle('Over 3 months', l.olderThan3Months, (v) => l.olderThan3Months = v),
            toggle('Blunt stump', l.bluntStump, (v) => l.bluntStump = v),
            toggle('Bridging collaterals', l.bridging, (v) => l.bridging = v),
            toggle('Side branch at occlusion', l.sideBranch, (v) => l.sideBranch = v),
            _Stepper(
                label: 'Segments not seen beyond',
                value: l.beyondSegments,
                max: 6,
                onChanged: (v) => setState(() => l.beyondSegments = v)),
          ]),
        group('Bifurcation', [
          Pill(label: 'None', selected: l.bifurcation.isEmpty, onTap: () => setState(() => l.bifurcation = '')),
          for (final b in bifurcationTypes.keys)
            Pill(label: 'Type $b', selected: l.bifurcation == b, onTap: () => setState(() => l.bifurcation = b)),
          if (l.bifurcation.isNotEmpty) toggle('Angle under 70°', l.angleUnder70, (v) => l.angleUnder70 = v),
        ]),
        group('Trifurcation (diseased segments)', [
          Segmented(
              options: const ['None', '1', '2', '3', '4'],
              value: l.trifurcation == 0 ? 'None' : '${l.trifurcation}',
              clearable: false,
              onChanged: (v) => setState(() => l.trifurcation = v == 'None' ? 0 : int.parse(v!))),
        ]),
        group('Other features', [
          toggle('Aorto-ostial', l.aortoOstial, (v) => l.aortoOstial = v),
          toggle('Severe tortuosity', l.tortuous, (v) => l.tortuous = v),
          toggle('Length over 20 mm', l.longer20mm, (v) => l.longer20mm = v),
          toggle('Heavy calcification', l.calcified, (v) => l.calcified = v),
          toggle('Thrombus', l.thrombus, (v) => l.thrombus = v),
        ]),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: C.red),
            onPressed: () => setState(() {
              lesions.remove(l);
              sel = null;
            }),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Remove lesion'),
          ),
        ),
      ]),
    );
  }

  Widget _resultPanel(bool inRecord, {bool shrink = false}) {
    final t = total;
    final cat = calc.syntaxCategory({'syntax_score': t}) ?? '';
    final (bg, fg) = t <= 22 ? (C.greenSoft, C.greenInk) : t <= 32 ? (C.amberChip, C.amberInk) : (C.redSoft, C.red);
    return ListView(shrinkWrap: shrink, physics: shrink ? const NeverScrollableScrollPhysics() : null, children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: C.nav, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('SYNTAX score', style: TextStyle(color: C.navInk, fontSize: 13, fontWeight: FontWeight.w600)),
          Semantics(
            liveRegion: true,
            child: Text(_n(t),
                style: const TextStyle(color: Colors.white, fontSize: 56, fontWeight: FontWeight.w700, fontFeatures: tabular)),
          ),
          if (lesions.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
              child: Text(cat, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w700)),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      Panel(
        padding: const EdgeInsets.all(14),
        child: _Stepper(
            label: 'Diffusely diseased segments', value: diffuse, max: 25, onChanged: (v) => setState(() => diffuse = v)),
      ),
      const SizedBox(height: 14),
      if (inRecord && widget.onSave != null) ...[
        FilledButton(
          onPressed: lesions.isEmpty
              ? null
              : () {
                  widget.onSave!(t, lesions.map((l) => l.toJson()).toList(), left, diffuse);
                  Navigator.pop(context);
                },
          child: const Text('Save to record'),
        ),
        const SizedBox(height: 10),
        const Text('Saving writes the score, the dominance and every lesion to the record.',
            style: TextStyle(fontSize: 13, color: C.ink3, height: 1.4)),
      ] else
        OutlinedButton(
            onPressed: lesions.isEmpty
                ? null
                : () => setState(() {
                      lesions = [];
                      sel = null;
                      diffuse = 0;
                    }),
            child: const Text('Clear')),
    ]);
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.label, required this.value, required this.max, required this.onChanged});
  final String label;
  final int value, max;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text(label, style: const TextStyle(fontSize: 14, color: C.ink2))),
        const SizedBox(width: 10),
        IconButton.outlined(
            tooltip: 'Decrease $label',
            onPressed: value > 0 ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove)),
        SizedBox(
            width: 36,
            child: Text('$value',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFeatures: tabular))),
        IconButton.outlined(
            tooltip: 'Increase $label', onPressed: value < max ? () => onChanged(value + 1) : null, icon: const Icon(Icons.add)),
      ]);
}
