import 'package:flutter/material.dart';

import '../../calc/syntax.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';
import 'syntax_model.dart';

/// One lesion on a phone: first its segments, then what else it has.
class LesionPage extends StatelessWidget {
  const LesionPage({super.key, required this.model});
  final SyntaxModel model;

  @override
  Widget build(BuildContext context) => KitTheme(
        child: ListenableBuilder(
          listenable: model,
          builder: (context, _) {
            final l = model.open;
            // Removed, or taken back with Undo: the page is on its way out.
            if (l == null) return const Scaffold(backgroundColor: C.bg);
            final choosing = model.choosing || l.segs.isEmpty, n = l.segs.length;
            return PopScope(
              // From the segments back to the details, unless there is nothing to show there.
              canPop: !choosing || n == 0,
              onPopInvokedWithResult: (popped, _) => popped ? null : model.choose(false),
              child: Scaffold(
                backgroundColor: C.bg,
                body: SafeArea(
                  bottom: false,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    KitBar(
                      title: 'SYNTAX score',
                      subtitle: n == 0 ? 'New lesion' : _summary(model, l),
                      onBack: () => Navigator.maybePop(context),
                      action: IconButton(onPressed: model.canUndo ? () => _undo(context) : null, icon: const Icon(Icons.undo), tooltip: 'Undo'),
                    ),
                    Expanded(
                      child: ListView(
                        key: ValueKey(choosing),
                        padding: EdgeInsets.fromLTRB(16, 4, 16, listEnd + (choosing ? 0 : MediaQuery.paddingOf(context).bottom)),
                        children: choosing ? [SegmentPicker(model: model)] : _details(context, l),
                      ),
                    ),
                    if (choosing)
                      BottomActions(children: [
                        FilledButton(
                            onPressed: n == 0 ? null : () => model.choose(false),
                            child: Text(n == 0 ? 'Choose a segment' : 'Done, $n ${n == 1 ? 'segment' : 'segments'}')),
                      ]),
                  ]),
                ),
              ),
            );
          },
        ),
      );

  void _undo(BuildContext context) {
    model.undo();
    if (model.open == null) Navigator.pop(context);
  }

  List<Widget> _details(BuildContext context, Lesion l) => [
        Row(children: [
          const Expanded(child: KitHeading('Segments')),
          TextButton(onPressed: () => model.choose(true), child: const Text('Change')),
        ]),
        for (final id in l.segs)
          _SegmentTile(segment: segmentById[id] ?? Segment(id, id, null, null), left: model.leftDominant, on: true, onTap: () => model.choose(true)),
        _NotCounted(model: model, lesion: l),
        const KitHeading('Details'),
        LesionDetails(model: model, lesion: l),
        const SizedBox(height: 10),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: C.red),
          onPressed: () {
            Navigator.pop(context);
            model.removeOpen();
          },
          child: const Text('Remove lesion'),
        ),
      ];
}

String _summary(SyntaxModel m, Lesion l) {
  final p = m.scoreOf(l);
  return 'Lesion ${m.openNumber} · ${points(p)} ${p == 1 ? 'point' : 'points'}';
}

/// One lesion on the right side of a tablet, segments and details side by side where they fit.
class LesionPane extends StatelessWidget {
  const LesionPane({super.key, required this.model});
  final SyntaxModel model;

  @override
  Widget build(BuildContext context) {
    final l = model.open!, p = model.scoreOf(l);
    final segments = [const KitHeading('Segments'), SegmentPicker(model: model), _NotCounted(model: model, lesion: l)];
    final details = [const KitHeading('Details'), LesionDetails(model: model, lesion: l)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
        child: KitBar(
          title: l.segs.isEmpty ? 'New lesion' : 'Lesion ${model.openNumber}',
          subtitle: l.segs.isEmpty ? 'Choose its segments' : '${points(p)} ${p == 1 ? 'point' : 'points'}',
          action: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(onPressed: model.removeOpen, icon: const Icon(Icons.delete_outline), tooltip: 'Remove lesion'),
            IconButton(onPressed: model.close, icon: const Icon(Icons.close), tooltip: 'Close lesion'),
          ]),
        ),
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) => ListView(
            key: ValueKey(model.openNumber),
            padding: const EdgeInsets.fromLTRB(24, 0, 24, listEnd),
            children: box.maxWidth < 640
                ? [...segments, ...details]
                : [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 20, children: [
                      Expanded(flex: 4, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: segments)),
                      Expanded(flex: 5, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: details)),
                    ]),
                  ],
          ),
        ),
      ),
    ]);
  }
}

class _NotCounted extends StatelessWidget {
  const _NotCounted({required this.model, required this.lesion});
  final SyntaxModel model;
  final Lesion lesion;
  @override
  Widget build(BuildContext context) {
    final names = model.notCounted(lesion);
    if (names.isEmpty) return const SizedBox.shrink();
    return KitCaution(
        text: '${names.join(', ')} ${names.length == 1 ? 'does' : 'do'} not count when the ${model.leftDominant ? 'left' : 'right'} side is dominant. '
            'Check the segments or the dominance.');
  }
}

/// The segments of one vessel at a time, each with its weight.
class SegmentPicker extends StatefulWidget {
  const SegmentPicker({super.key, required this.model});
  final SyntaxModel model;
  @override
  State<SegmentPicker> createState() => _SegmentPickerState();
}

class _SegmentPickerState extends State<SegmentPicker> {
  late String vessel = _start();
  late int lesion = widget.model.openNumber;

  String _start() {
    final segs = widget.model.open?.segs ?? const [];
    return vesselGroups.keys.firstWhere((v) => segs.isNotEmpty && vesselGroups[v]!.contains(segs.first), orElse: () => 'LAD');
  }

  @override
  void didUpdateWidget(SegmentPicker old) {
    super.didUpdateWidget(old);
    if (lesion == widget.model.openNumber) return;
    lesion = widget.model.openNumber;
    vessel = _start();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.model, segs = m.open?.segs ?? const <String>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitSegments<String>(
          label: 'Vessel',
          choices: {for (final v in vesselGroups.keys) v: v == 'Circumflex' ? 'LCx' : v},
          value: vessel,
          onChanged: (v) => setState(() => vessel = v)),
      const SizedBox(height: 10),
      for (final id in vesselGroups[vessel]!)
        // One that this dominance doesn't have shows only where it is already chosen, so it can be taken out.
        if (segmentById[id]!.weight(m.leftDominant) != null || segs.contains(id))
          _SegmentTile(segment: segmentById[id]!, left: m.leftDominant, on: segs.contains(id), onTap: () => m.toggleSegment(id)),
      const KitNote(Icons.info_outline, 'Tap every segment this lesion crosses. The number on the right is the segment’s weight.'),
    ]);
  }
}

class _SegmentTile extends StatelessWidget {
  const _SegmentTile({required this.segment, required this.left, required this.on, required this.onTap});
  final Segment segment;
  final bool left, on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final weight = points(segment.weight(left) ?? 0), ink = on ? C.tonalInk : C.ink;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: on,
        label: 'Segment ${segment.id}, ${segment.name}, weight $weight',
        excludeSemantics: true,
        child: Material(
          color: on ? C.tonal : C.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14), side: BorderSide(color: on ? C.blue : C.borderStrong, width: on ? 2 : 1)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(spacing: 8, children: [
                  ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 30), child: Text(segment.id, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: on ? ink : C.ink3))),
                  Expanded(child: Text(segment.name, style: TextStyle(fontSize: 16, fontWeight: on ? FontWeight.w600 : FontWeight.w400, color: ink))),
                  Text('× $weight', style: const TextStyle(fontSize: 14, color: C.ink3, fontFeatures: tabular)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Everything about a lesion that adds points.
class LesionDetails extends StatelessWidget {
  const LesionDetails({super.key, required this.model, required this.lesion});
  final SyntaxModel model;
  final Lesion lesion;

  @override
  Widget build(BuildContext context) {
    final l = lesion;
    Widget yes(String label, bool on, void Function(Lesion l, bool v) set) => KitPill(label, on: on, onTap: () => model.edit((l) => set(l, !on)));
    final medina = bifurcationTypes[l.bifurcation]?.split(' · ').last;
    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(18),
      elevation: .6,
      shadowColor: const Color(0x33101828),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _part('Lesion type', [
            KitPill('50–99% stenosis', on: !l.totalOcclusion, onTap: () => model.edit((l) => l.totalOcclusion = false)),
            KitPill('Total occlusion', on: l.totalOcclusion, onTap: () => model.edit((l) => l.totalOcclusion = true)),
          ]),
          if (l.totalOcclusion) ...[
            _part('The occlusion', [
              yes('Over 3 months', l.olderThan3Months, (l, v) => l.olderThan3Months = v),
              yes('Blunt stump', l.bluntStump, (l, v) => l.bluntStump = v),
              yes('Bridging collaterals', l.bridging, (l, v) => l.bridging = v),
              yes('Side branch at occlusion', l.sideBranch, (l, v) => l.sideBranch = v),
            ]),
            _part('Segments not seen beyond it', [
              CountStepper(
                  label: 'Segments not seen beyond the occlusion',
                  value: l.beyondSegments,
                  max: SyntaxModel.maxBeyond,
                  onChanged: (v) => model.edit((l) => l.beyondSegments = v)),
            ]),
          ],
          _part(
            'Bifurcation',
            [
              KitPill('None', on: l.bifurcation.isEmpty, onTap: () => model.edit((l) => l.bifurcation = '')),
              for (final b in bifurcationTypes.keys) KitPill(b, on: l.bifurcation == b, onTap: () => model.edit((l) => l.bifurcation = b)),
            ],
            under: medina == null ? null : 'Type ${l.bifurcation}, $medina: adds ${'ABC'.contains(l.bifurcation) ? 1 : 2}',
          ),
          _part('Also present', [
            // Only a bifurcation has this angle.
            if (l.bifurcation.isNotEmpty) yes('Angle under 70°', l.angleUnder70, (l, v) => l.angleUnder70 = v),
            yes('Aorto-ostial', l.aortoOstial, (l, v) => l.aortoOstial = v),
            yes('Severe tortuosity', l.tortuous, (l, v) => l.tortuous = v),
            yes('Over 20 mm', l.longer20mm, (l, v) => l.longer20mm = v),
            yes('Heavy calcification', l.calcified, (l, v) => l.calcified = v),
            yes('Thrombus', l.thrombus, (l, v) => l.thrombus = v),
          ]),
          _part('Diseased segments at a trifurcation', [
            CountStepper(label: 'Diseased segments at a trifurcation', value: l.trifurcation, max: 4, onChanged: (v) => model.edit((l) => l.trifurcation = v)),
          ]),
        ]),
      ),
    );
  }

  static Widget _part(String title, List<Widget> choices, {String? under}) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: choices),
          if (under != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(under, style: const TextStyle(fontSize: 13.5, color: C.ink3))),
        ]),
      );
}

/// A small number that is counted up and down.
class CountStepper extends StatelessWidget {
  const CountStepper({super.key, required this.label, required this.value, required this.max, required this.onChanged});
  final String label;
  final int value, max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, String tip, int next, bool can) => IconButton.filled(
        tooltip: tip,
        style: IconButton.styleFrom(
            backgroundColor: C.tonal, foregroundColor: C.tonalInk, disabledBackgroundColor: C.track, disabledForegroundColor: C.ink4, minimumSize: const Size(48, 48)),
        onPressed: can ? () => onChanged(next) : null,
        icon: Icon(icon));
    return Semantics(
      label: label,
      container: true,
      explicitChildNodes: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        step(Icons.remove, 'One less', value - 1, value > 0),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48),
          child: Semantics(
              liveRegion: true,
              child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFeatures: tabular))),
        ),
        step(Icons.add, 'One more', value + 1, value < max),
      ]),
    );
  }
}
