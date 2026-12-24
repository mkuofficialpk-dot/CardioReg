// The flow sheet on the screen: times as columns, the row names fixed at the left, the next column peeking in. The same
// table for the hours, the ICU labs and the fluid shifts. Tap a column to check or change it.

import 'package:flutter/material.dart';

import '../../theme.dart';

class FlowColumn {
  const FlowColumn({required this.title, required this.sub, required this.cells, required this.checked, required this.onTap, this.red = const {}});

  /// "08:00" and under it "+0 h".
  final String title, sub;

  /// One per row name; empty when nothing was written.
  final List<String> cells;

  /// Row numbers that need a look.
  final Set<int> red;
  final bool checked;
  final VoidCallback onTap;
}

class FlowTable extends StatelessWidget {
  const FlowTable({super.key, required this.rows, required this.columns, this.scroll});

  /// Row names, with the unit when it stands on its own line ("Noradrenaline", "mL/h").
  final List<(String, String?)> rows;
  final List<FlowColumn> columns;
  final ScrollController? scroll;

  static double _scale(BuildContext context) => (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 1.8);

  /// How wide one column is, to scroll to an hour.
  static double columnWidth(BuildContext context) => 74 * _scale(context);

  static const _line = Border(bottom: BorderSide(color: C.divider));

  @override
  Widget build(BuildContext context) {
    final k = _scale(context);
    final row = 38 * k, head = 50 * k, col = columnWidth(context), names = 104 * (1 + (k - 1) * .7);
    const nameStyle = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink3, height: 1.2);

    Widget column(FlowColumn c) {
      final ground = c.checked ? null : const Color(0xFFFFFCF2);
      final spoken = [
        for (final (i, cell) in c.cells.indexed)
          if (cell.isNotEmpty) '${rows[i].$1} $cell${c.red.contains(i) ? ', needs a look' : ''}',
      ].join(', ');
      return Semantics(
        button: true,
        label: '${c.title}, ${c.sub}, ${c.checked ? 'confirmed' : 'to check'}. $spoken',
        excludeSemantics: true,
        onTap: c.onTap,
        child: InkWell(
          onTap: c.onTap,
          child: Column(children: [
            Ink(
              height: head,
              width: col,
              decoration: BoxDecoration(color: c.checked ? C.blueSoft : C.amberChip, border: _line),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(c.title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, fontFeatures: tabular, height: 1.25)),
                  if (c.checked) const Padding(padding: EdgeInsets.only(left: 2), child: Icon(Icons.check, size: 14, color: C.blue)),
                ]),
                Text(c.sub, style: const TextStyle(fontSize: 11.5, color: C.ink4, fontFeatures: tabular, height: 1.25)),
              ]),
            ),
            for (final (i, cell) in c.cells.indexed)
              Ink(
                height: row,
                width: col,
                decoration: BoxDecoration(color: c.red.contains(i) ? const Color(0xFFFEECEB) : ground, border: _line),
                child: Center(
                  child: Text(cell,
                      maxLines: 1,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: c.red.contains(i) ? FontWeight.w700 : FontWeight.w500,
                          color: c.red.contains(i) ? C.red : C.ink,
                          fontFeatures: tabular)),
                ),
              ),
          ]),
        ),
      );
    }

    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      elevation: .6,
      shadowColor: const Color(0x33101828),
      child: SizedBox(
        height: head + row * rows.length,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ExcludeSemantics(
            child: Container(
              width: names,
              decoration: const BoxDecoration(color: Color(0xFFF8FAFC), border: Border(right: BorderSide(color: C.divider))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                    height: head,
                    decoration: const BoxDecoration(border: _line),
                    padding: const EdgeInsets.only(left: 12),
                    alignment: Alignment.centerLeft,
                    child: const Text('Time', style: nameStyle)),
                for (final (name, unit) in rows)
                  Container(
                    height: row,
                    decoration: const BoxDecoration(border: _line),
                    padding: const EdgeInsets.only(left: 12, right: 4),
                    alignment: Alignment.centerLeft,
                    child: unit == null
                        ? Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle)
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text('$name\n$unit', style: nameStyle.copyWith(fontSize: 12, height: 1.15)),
                          ),
                  ),
              ]),
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: scroll,
              scrollDirection: Axis.horizontal,
              primary: false,
              itemExtent: col,
              itemCount: columns.length,
              itemBuilder: (_, i) => column(columns[i]),
            ),
          ),
        ]),
      ),
    );
  }
}
