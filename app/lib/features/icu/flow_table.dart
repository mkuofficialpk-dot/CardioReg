import 'package:flutter/material.dart';

import '../../theme.dart';

/// One column of a [FlowTable]: a time, a shift or a point after the arrival.
class FlowColumn {
  const FlowColumn({required this.head, this.sub, required this.cells, this.onTap, this.toCheck = false, this.strong = false});
  final String head;
  final String? sub;

  /// Text, and whether it is out of the usual range.
  final List<(String, bool)> cells;
  final VoidCallback? onTap;

  /// Read from a photo and not confirmed yet.
  final bool toCheck;

  /// A total.
  final bool strong;
}

/// The flow sheet as on paper: names at the left stay in place, the columns move sideways.
class FlowTable extends StatelessWidget {
  const FlowTable({super.key, required this.corner, required this.labels, required this.columns, this.labelWidth = 92, this.columnWidth = 64, this.lastBold = false});
  final String corner;
  final List<String> labels;
  final List<FlowColumn> columns;
  final double labelWidth, columnWidth;

  /// The last row is a sum.
  final bool lastBold;

  static const _amber = Color(0xFFFFF7E6);

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final row = 38.0 * scale, head = 46.0 * scale, side = labelWidth * (scale > 1 ? 1 + (scale - 1) * .6 : 1);
    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      elevation: .6,
      shadowColor: const Color(0x33101828),
      child: LayoutBuilder(builder: (context, box) {
        final least = columnWidth * scale, room = box.maxWidth - side;
        final width = columns.isEmpty ? least : (room / columns.length).clamp(least, least * 1.7);
        return SizedBox(
          height: head + row * labels.length,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              width: side,
              decoration: const BoxDecoration(color: Color(0xFFFBFCFD), border: Border(right: BorderSide(color: C.divider))),
              child: ExcludeSemantics(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _name(corner, head, bold: true),
                  for (final (i, l) in labels.indexed) _name(l, row, bold: lastBold && i == labels.length - 1),
                ]),
              ),
            ),
            Expanded(
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemExtent: width,
                itemCount: columns.length,
                itemBuilder: (_, i) => _column(columns[i], head, row),
              ),
            ),
          ]),
        );
      }),
    );
  }

  static const _line = BoxDecoration(border: Border(bottom: BorderSide(color: C.divider)));

  Widget _name(String text, double height, {bool bold = false}) => Container(
        height: height,
        padding: const EdgeInsets.only(left: 14, right: 6),
        alignment: Alignment.centerLeft,
        decoration: _line,
        child: Text(text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, height: 1.15, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: bold ? C.ink : C.ink3)),
      );

  Widget _column(FlowColumn c, double head, double row) {
    final said = [
      [c.head, if (c.sub != null) c.sub!].join(', '),
      if (c.toCheck) 'to check',
      for (final (i, (text, odd)) in c.cells.indexed)
        if (text.isNotEmpty) '${labels[i]} $text${odd ? ', out of range' : ''}',
    ].join('; ');
    return Semantics(
      button: c.onTap != null,
      label: said,
      excludeSemantics: true,
      onTap: c.onTap,
      child: Material(
        color: c.toCheck ? _amber : Colors.transparent,
        child: InkWell(
          onTap: c.onTap,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: head,
              decoration: _line,
              alignment: Alignment.center,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(c.head, maxLines: 1, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: c.toCheck ? C.warn : C.ink, fontFeatures: tabular)),
                if (c.sub != null) Text(c.sub!, maxLines: 1, style: const TextStyle(fontSize: 11.5, color: C.ink4, fontFeatures: tabular)),
              ]),
            ),
            for (final (i, (text, odd)) in c.cells.indexed)
              Container(
                height: row,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(color: odd ? C.redSoft : null, border: _line.border),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(text,
                      maxLines: 1,
                      style: TextStyle(
                          fontSize: 14.5,
                          color: odd ? C.red : C.ink,
                          fontWeight: odd || c.strong || (lastBold && i == labels.length - 1) ? FontWeight.w700 : FontWeight.w400,
                          fontFeatures: tabular)),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
