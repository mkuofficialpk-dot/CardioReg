import 'package:flutter/material.dart';

import '../../data/analysis.dart';
import '../../data/reports.dart' show Table2;
import '../../data/stats.dart' show fmt;
import '../../theme.dart';

/// What was seen, beside [C.blue] for what was expected.
const _seen = Color(0xFF0E9384);
const _interval = Color(0xFF9DB7F5), _grid = Color(0xFFE4E7EC);

/// A white card with a chart, its title and one line of explanation.
class ChartCard extends StatelessWidget {
  const ChartCard({super.key, required this.title, this.note, this.legend = const [], required this.child});
  final String title;
  final String? note;
  final List<(Color, String)> legend;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(18),
        elevation: .6,
        shadowColor: const Color(0x33101828),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(header: true, child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            if (note != null) Text(note!, style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.4)),
            if (legend.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 18, runSpacing: 4, children: [
                  for (final (color, name) in legend)
                    Row(mainAxisSize: MainAxisSize.min, spacing: 7, children: [
                      Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
                      Text(name, style: const TextStyle(fontSize: 13.5, color: C.ink2)),
                    ]),
                ]),
              ),
            const SizedBox(height: 14),
            child,
          ]),
        ),
      );
}

/// How often each complication happened: a dot, and a line for the likely range. Most frequent first.
class RatesChart extends StatelessWidget {
  const RatesChart(this.rates, {super.key});
  final List<Rate> rates;

  static double _share(Rate r) => r.events / r.known;

  @override
  Widget build(BuildContext context) {
    final sorted = [...rates]..sort((a, b) => _share(b).compareTo(_share(a)));
    final most = sorted.fold<double>(0, (m, r) => r.high > m ? r.high : m) * 100;
    final top = const [10, 20, 40, 60, 80, 100].firstWhere((t) => t >= most, orElse: () => 100);
    String pct(double v) => '${(v * 100).toStringAsFixed(1)}%';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Stack(children: [
        const Positioned.fill(child: CustomPaint(painter: _Grid())),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final r in sorted)
            Semantics(
              label: '${r.label}: ${pct(_share(r))}, ${r.events} of ${r.known}. Likely between ${pct(r.low)} and ${pct(r.high)}.',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.end, spacing: 12, children: [
                    Expanded(child: Text(r.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.3))),
                    Text.rich(
                      TextSpan(text: pct(_share(r)), style: const TextStyle(fontWeight: FontWeight.w700, color: C.ink), children: [
                        TextSpan(text: '  ${r.events} of ${r.known}', style: const TextStyle(fontWeight: FontWeight.w400, color: C.ink3)),
                      ]),
                      style: const TextStyle(fontSize: 13.5, fontFeatures: tabular),
                    ),
                  ]),
                  SizedBox(height: 18, child: CustomPaint(painter: _Interval(_share(r) * 100 / top, r.low * 100 / top, r.high * 100 / top))),
                ]),
              ),
            ),
        ]),
      ]),
      ExcludeSemantics(
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (var i = 0; i <= 4; i++) Text('${(top * i / 4).round()}%', style: const TextStyle(fontSize: 12, color: C.ink4)),
        ]),
      ),
    ]);
  }
}

class _Grid extends CustomPainter {
  const _Grid();
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()..color = _grid;
    for (var i = 0; i <= 4; i++) {
      final x = size.width * i / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
  }

  @override
  bool shouldRepaint(_Grid old) => false;
}

class _Interval extends CustomPainter {
  const _Interval(this.at, this.low, this.high);
  final double at, low, high;
  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    canvas.drawLine(
        Offset(size.width * low, y),
        Offset(size.width * high.clamp(0, 1), y),
        Paint()
          ..color = _interval
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round);
    final dot = Offset(size.width * at, y);
    canvas
      ..drawCircle(dot, 7.5, Paint()..color = C.surface)
      ..drawCircle(dot, 5.5, Paint()..color = C.blue);
  }

  @override
  bool shouldRepaint(_Interval old) => at != old.at || low != old.low || high != old.high;
}

/// Bars that stand on one line. Each has its number on top; [bars] with several values stand side by side.
class BarsChart extends StatelessWidget {
  const BarsChart(this.bars, {super.key});
  final List<({String label, String? under, List<(double, Color)> values})> bars;

  static BarsChart years(List<(String, int)> years) =>
      BarsChart([for (final (y, n) in years) (label: y, under: null, values: [(n.toDouble(), C.blue)])]);

  static BarsChart risk(List<RiskBand> bands) => BarsChart([
        for (final b in bands)
          (
            label: b.label,
            under: b.patients == 0 ? 'nobody' : '${b.patients} ${b.patients == 1 ? 'patient' : 'patients'}',
            values: b.patients == 0 ? const [] : [(b.expected, C.blue), (b.seen.toDouble(), _seen)],
          ),
      ]);

  static const riskLegend = [(C.blue, 'Expected'), (_seen, 'Seen')];
  static const _height = 130.0;

  @override
  Widget build(BuildContext context) {
    final top = [for (final b in bars) for (final v in b.values) v.$1].fold<double>(0, (m, v) => v > m ? v : m);
    String number(double v) => v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);
    return LayoutBuilder(builder: (context, box) {
      // Many years slide sideways instead of being squeezed.
      final each = (box.maxWidth / (bars.isEmpty ? 1 : bars.length)).clamp(64.0, 190.0);
      final wide = (each - 22).clamp(20.0, 96.0);
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: each * bars.length > box.maxWidth + 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final b in bars)
              Semantics(
                container: true,
                child: SizedBox(
                  width: each,
                  child: Column(children: [
                    Container(
                      constraints: const BoxConstraints(minHeight: _height + 26),
                      alignment: Alignment.bottomCenter,
                      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF98A2B3)))),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, spacing: 2, children: [
                        for (final (v, color) in b.values)
                          SizedBox(
                            width: b.values.length == 1 ? wide * .62 : wide / b.values.length,
                            child: Column(mainAxisSize: MainAxisSize.min, spacing: 3, children: [
                              FittedBox(child: Text(number(v), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, fontFeatures: tabular))),
                              if (v > 0)
                                Container(
                                    height: (_height * v / top).clamp(2, _height),
                                    decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.vertical(top: Radius.circular(4)))),
                            ]),
                          ),
                      ]),
                    ),
                    const SizedBox(height: 6),
                    Text(b.label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                    if (b.under != null) Text(b.under!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: C.ink4)),
                  ]),
                ),
              ),
          ]),
        ),
      );
    });
  }
}

/// A table of results. The first column names the line; the others slide sideways when there are too many.
/// Several values in one cell (separated by "·") stand under each other.
class ResultTable extends StatelessWidget {
  const ResultTable(this.table, {super.key});
  final Table2 table;

  static bool _clear(Object? p) => '$p' == '<0.001' || (double.tryParse('$p') ?? 1) < .05;

  @override
  Widget build(BuildContext context) {
    // The name of the test stands under the variable, so it needs no column.
    final test = table.headers.indexOf('Test');
    final columns = [for (var i = 0; i < table.headers.length; i++) if (i != test) i];
    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      elevation: .6,
      shadowColor: const Color(0x33101828),
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: box.maxWidth),
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
              columnWidths: {0: box.maxWidth < 600 ? const FixedColumnWidth(138) : const FlexColumnWidth(2)},
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                TableRow(children: [
                  for (final i in columns)
                    _cell(i, [table.headers[i].replaceAllMapped(RegExp(r' \(n=(\d+)\)$'), (m) => '\n${m[1]}')],
                        const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink3, height: 1.35)),
                ]),
                for (final r in table.rows)
                  TableRow(decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.divider))), children: [
                    for (final i in columns)
                      i == 0
                          ? _cell(0, ['${r[0]}', if (test > 0 && '${r[test] ?? ''}'.isNotEmpty) '${r[test]}'],
                              const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.35))
                          : _cell(
                              i,
                              '${r[i] ?? ''}'.split('·').map((v) => v.trim()).toList(),
                              TextStyle(
                                  fontSize: 14,
                                  height: 1.4,
                                  fontFeatures: tabular,
                                  fontWeight: table.headers[i] == 'p' && _clear(r[i]) ? FontWeight.w700 : FontWeight.w400)),
                  ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cell(int column, List<String> lines, TextStyle style) => Padding(
        padding: EdgeInsets.fromLTRB(column == 0 ? 16 : 8, 11, column == table.headers.length - 1 ? 16 : 8, 11),
        child: Column(crossAxisAlignment: column == 0 ? CrossAxisAlignment.start : CrossAxisAlignment.end, children: [
          for (final (i, l) in lines.indexed)
            Text(l,
                textAlign: column == 0 ? TextAlign.start : TextAlign.end,
                style: i == 0 || column != 0 ? style : const TextStyle(fontSize: 12, color: C.ink4, height: 1.35)),
        ]),
      );
}
