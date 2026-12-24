import 'package:flutter/material.dart';

import '../../calc/scores.dart' show parseRange, toNum;
import '../../fields.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show fmtDate, isoDate, toast;
import '../../widgets/kit.dart';
import 'record_fields.dart';
import 'record_model.dart';

typedef ListRow = Map<String, Object?>;

List<ListRow> rowsOf(RecordModel m, String key) =>
    [for (final r in (m.data[key] as List?) ?? const []) if (r is Map) r.cast<String, Object?>()];

/// Adds a row (at null) or changes one. Taking it out is in the same sheet.
Future<void> editRow(BuildContext context, RecordModel m, String key, {int? at}) async {
  final def = Fields.byKey[key]!, rows = rowsOf(m, key), inr = key == 'inr_log';
  final start = at == null ? (inr ? {'date': isoDate(DateTime.now())} : {'config': 'Single'}) : rows[at];
  final r = await kitSheet<ListRow>(context,
      plain: false, builder: (_) => _RowSheet(def: def, start: start, title: inr ? 'INR reading' : 'Graft', isNew: at == null));
  if (r == null || !context.mounted) return;
  final next = [...rows];
  if (at != null) next.removeAt(at);
  if (r.isNotEmpty) next.insert(at ?? next.length, r);
  if (inr) next.sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
  m.set(key, next);
  if (r.isEmpty) toast(context, inr ? 'Reading removed.' : 'Graft removed.', action: 'Undo', onAction: m.undo);
}

class _RowSheet extends StatefulWidget {
  const _RowSheet({required this.def, required this.start, required this.title, required this.isNew});
  final FieldDef def;
  final ListRow start;
  final String title;
  final bool isNew;
  @override
  State<_RowSheet> createState() => _RowSheetState();
}

class _RowSheetState extends State<_RowSheet> {
  late final ListRow row = {...widget.start};
  late final _boxes = {
    for (final c in widget.def.cols ?? const <FieldCol>[])
      if (c.type == 'n' || c.type == 't') c.k: TextEditingController(text: filled(row[c.k]) ? '${row[c.k]}' : ''),
  };

  /// A reading without its number, or a graft that goes nowhere, says nothing.
  bool get _enough => widget.def.k == 'inr_log' ? toNum(row['inr']) != null && filled(row['date']) : filled(row['conduit']) && filled(row['target']);

  @override
  void dispose() {
    for (final b in _boxes.values) {
      b.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cols = widget.def.cols ?? const <FieldCol>[];
    return KitSheetBody(
      footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: [
        FilledButton(
          onPressed: _enough ? () => Navigator.pop(context, <String, Object?>{for (final e in row.entries) if (filled(e.value)) e.key: e.value}) : null,
          child: Text(widget.isNew ? 'Add' : 'Save'),
        ),
        if (!widget.isNew)
          TextButton(
              onPressed: () => Navigator.pop(context, <String, Object?>{}),
              style: TextButton.styleFrom(foregroundColor: C.red),
              child: const Text('Remove')),
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
        KitSheetTitle(widget.title),
        for (final c in cols)
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 6, children: [
            KitFieldName(c.label),
            switch (c.type) {
              's' => Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final o in c.opts ?? const <String>[])
                    KitPill(o, on: row[c.k] == o, onTap: () => setState(() => row[c.k] = row[c.k] == o ? null : o)),
                ]),
              'd' => DateBox(name: c.label, value: row[c.k]?.toString(), onChanged: (v) => setState(() => row[c.k] = v)),
              _ => KitField(
                  label: c.label,
                  named: false,
                  controller: _boxes[c.k]!,
                  keyboard: c.type == 'n' ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
                  onChanged: (v) => setState(() => row[c.k] = c.type == 'n' ? numOrText(v) : v),
                ),
            },
          ]),
      ]),
    );
  }
}

/// Amber box above a list that a machine read.
class _ListToCheck extends StatelessWidget {
  const _ListToCheck({required this.model, required this.listKey, required this.text});
  final RecordModel model;
  final String listKey, text;
  @override
  Widget build(BuildContext context) => !model.record.unverified.contains(listKey)
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: KitCaution(text: text, action: SoftButton(label: 'Confirm', small: true, onPressed: () => model.confirm([listKey]))));
}

// ---------------------------------------------------------------------- grafts

/// The grafts there are, and the quick way to add more: one conduit, then every target it goes to.
class GraftsView extends StatelessWidget {
  const GraftsView({super.key, required this.model, required this.conduit, required this.targets, required this.onConduit, required this.onTarget});
  final RecordModel model;
  final String conduit;
  final Set<String> targets;
  final ValueChanged<String> onConduit, onTarget;

  static List<String> _opts(String col) => Fields.byKey['graft_list']!.cols!.firstWhere((c) => c.k == col).opts ?? const [];

  static String _detail(ListRow r) => [
        if (filled(r['config'])) '${r['config']}',
        if (filled(r['flow'])) '${r['flow']} mL/min',
        if (filled(r['pi'])) 'PI ${r['pi']}',
      ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final rows = rowsOf(model, 'graft_list');
    final list = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitHeading(rows.isEmpty ? 'Grafts' : 'Grafts · ${rows.length}'),
      _ListToCheck(model: model, listKey: 'graft_list', text: 'These grafts were read from the file. Compare them with it.'),
      KitGroup(children: [
        if (rows.isEmpty) const KitRow(title: 'No grafts yet', detail: 'Choose the conduit, then tap each target.'),
        for (final (i, r) in rows.indexed)
          KitRow(
            title: '${r['conduit'] ?? '?'} to ${r['target'] ?? '?'}',
            detail: _detail(r).isEmpty ? null : _detail(r),
            onTap: () => editRow(context, model, 'graft_list', at: i),
            trailing: const Icon(Icons.edit_outlined, size: 21, color: C.ink3),
          ),
      ]),
    ]);
    final add = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const KitHeading('Add grafts'),
      Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(18),
        elevation: .6,
        shadowColor: const Color(0x33101828),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const KitFieldName('Conduit'),
            const SizedBox(height: 8),
            KitChoices<String>(choices: {for (final c in _opts('conduit')) c: c}, value: conduit, onChanged: onConduit),
            const SizedBox(height: 16),
            const KitFieldName('Tap each target'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final t in _opts('target')) KitPill(t, on: targets.contains(t), onTap: () => onTarget(t))]),
            const SizedBox(height: 6),
            TextButton(onPressed: () => editRow(context, model, 'graft_list'), child: const Text('Add one with flow and PI')),
          ]),
        ),
      ),
    ]);
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 640
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [list, add])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 16, children: [Expanded(child: list), Expanded(child: add)]),
    );
  }
}

// ---------------------------------------------------------------------- INR

class InrView extends StatelessWidget {
  const InrView({super.key, required this.model});
  final RecordModel model;

  @override
  Widget build(BuildContext context) {
    final rows = rowsOf(model, 'inr_log');
    final range = parseRange(model.data['target_inr']);
    final points = <(DateTime, double)>[
      for (final r in rows)
        if (DateTime.tryParse('${r['date'] ?? ''}') case final d?)
          if (toNum(r['inr']) case final v?) (d, v),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    Widget status(ListRow r) {
      final v = toNum(r['inr']);
      if (v == null || range == null) return const SizedBox.shrink();
      return v < range.$1
          ? const DotWord('Below range', C.red)
          : v > range.$2
              ? const DotWord('Above range', C.red)
              : const DotWord('In range', C.greenInk);
    }

    final list = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const KitHeading('Readings'),
      _ListToCheck(model: model, listKey: 'inr_log', text: 'These readings were read from the file. Compare them with it.'),
      KitGroup(children: [
        if (rows.isEmpty) const KitRow(title: 'No readings yet', detail: 'Time in range is worked out from two readings or more.'),
        // The newest first.
        for (var i = rows.length - 1; i >= 0; i--)
          KitRow(
            title: 'INR ${rows[i]['inr'] ?? '?'}',
            detail: [
              if (filled(rows[i]['date'])) fmtDate(rows[i]['date']),
              if (filled(rows[i]['dose'])) 'warfarin ${rows[i]['dose']} mg',
              if (filled(rows[i]['note'])) '${rows[i]['note']}',
            ].join(' · '),
            onTap: () => editRow(context, model, 'inr_log', at: i),
            trailing: status(rows[i]),
          ),
      ]),
    ]);
    if (points.length < 2) return list;
    final chart = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const KitHeading('INR over time'),
      _InrChart(points: points, range: range, ttr: model.data['ttr']),
    ]);
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth < 640
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [chart, list])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 16, children: [Expanded(flex: 3, child: chart), Expanded(flex: 2, child: list)]),
    );
  }
}

class _InrChart extends StatelessWidget {
  const _InrChart({required this.points, required this.range, required this.ttr});
  final List<(DateTime, double)> points;
  final (double, double)? range;
  final Object? ttr;

  @override
  Widget build(BuildContext context) {
    final target = range == null ? null : 'target ${_n(range!.$1)} to ${_n(range!.$2)}';
    final words = range == null
        ? 'Choose the target INR to see the time in range.'
        : filled(ttr)
            ? 'In range $ttr% of the time, $target'
            : 'The $target';
    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(18),
      elevation: .6,
      shadowColor: const Color(0x33101828),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(words, style: const TextStyle(fontSize: 13.5, color: C.ink3)),
          const SizedBox(height: 10),
          Semantics(
            label: 'INR chart, ${points.length} readings, the last one ${points.last.$2}. $words',
            image: true,
            child: ExcludeSemantics(
              child: SizedBox(height: 176, child: CustomPaint(painter: _InrPainter(points, range, DefaultTextStyle.of(context).style.fontFamily))),
            ),
          ),
        ]),
      ),
    );
  }
}

String _n(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

class _InrPainter extends CustomPainter {
  _InrPainter(this.points, this.range, this.font);
  final List<(DateTime, double)> points;
  final (double, double)? range;
  final String? font;

  @override
  void paint(Canvas canvas, Size size) {
    var top = 4.0;
    for (final p in points) {
      if (p.$2 > top) top = p.$2.ceilToDouble();
    }
    if (range != null && range!.$2 > top) top = range!.$2.ceilToDouble();
    top = top.clamp(4.0, 10.0);
    const left = 20.0, bottom = 20.0, head = 14.0, end = 30.0;
    final from = points.first.$1, days = points.last.$1.difference(from).inDays.clamp(1, 1 << 30);
    double x(DateTime d) => left + 8 + (size.width - left - end - 8) * d.difference(from).inDays / days;
    double y(double v) => head + (size.height - head - bottom) * (1 - (v.clamp(1.0, top) - 1) / (top - 1));

    void write(String text, Offset at, {Color color = C.ink4, bool bold = false, double anchor = 0, double size = 11.5}) {
      final p = TextPainter(
          text: TextSpan(text: text, style: TextStyle(fontFamily: font, fontSize: size, color: color, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
          textDirection: TextDirection.ltr)
        ..layout();
      p.paint(canvas, at - Offset(p.width * anchor, p.height / 2));
    }

    if (range != null) {
      canvas.drawRect(Rect.fromLTRB(left, y(range!.$2), size.width, y(range!.$1)), Paint()..color = const Color(0xFFE7F6EC));
    }
    for (var v = 1.0; v <= top; v += top > 6 ? 2 : 1) {
      canvas.drawLine(Offset(left, y(v)), Offset(size.width, y(v)), Paint()..color = C.track);
      write('${v.toInt()}', Offset(12, y(v)), anchor: 1);
    }
    final path = Path();
    for (final (i, p) in points.indexed) {
      i == 0 ? path.moveTo(x(p.$1), y(p.$2)) : path.lineTo(x(p.$1), y(p.$2));
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = C.blue
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke);
    for (final p in points) {
      final outside = range != null && (p.$2 < range!.$1 || p.$2 > range!.$2), at = Offset(x(p.$1), y(p.$2));
      canvas
        ..drawCircle(at, 6, Paint()..color = C.surface)
        ..drawCircle(at, 4, Paint()..color = outside ? C.red : C.blue);
    }
    write(_n(points.last.$2), Offset(x(points.last.$1) + 9, y(points.last.$2)), color: C.ink, bold: true, size: 12.5);
    write(fmtDate(isoDate(points.first.$1)), Offset(left, size.height - 7));
    write(fmtDate(isoDate(points.last.$1)), Offset(size.width, size.height - 7), anchor: 1);
  }

  @override
  bool shouldRepaint(_InrPainter old) => old.points != points || old.range != range;
}
