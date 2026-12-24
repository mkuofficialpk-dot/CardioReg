import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../widgets/kit.dart';
import 'icu_model.dart';
import 'icu_sheets.dart' show icuClock, icuDay, icuNumber;

/// Heart rate, mean pressure, urine and drug support over one day, one under the other on the same hours. A tap reads
/// every value at that hour.
class IcuChart extends StatefulWidget {
  const IcuChart({super.key, required this.model});
  final IcuModel model;
  @override
  State<IcuChart> createState() => _IcuChartState();
}

class _IcuChartState extends State<IcuChart> {
  int day = 0;
  double? _at;

  void _go(int to) {
    if (to < 0 || to >= widget.model.days) return;
    setState(() {
      day = to;
      _at = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.model;
    if (m.hours.isEmpty) return const _Nothing('No hours yet', 'The chart draws itself from the hours of the flow sheet.');
    final days = m.days;
    if (day >= days) day = days - 1;
    final points = m.points(day);
    final at = _at == null || points.isEmpty
        ? null
        : points.reduce((a, b) => (a.hour - _at!).abs() <= (b.hour - _at!).abs() ? a : b);
    final from = m.chartStart.add(Duration(days: day));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (days > 1)
        Row(children: [
          IconButton(onPressed: day == 0 ? null : () => _go(day - 1), icon: const Icon(Icons.chevron_left), tooltip: 'Day before'),
          Expanded(
            child: Text('Day ${day + 1} of $days, from ${icuDay(from)}, ${icuClock(from)}',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: C.ink2)),
          ),
          IconButton(onPressed: day == days - 1 ? null : () => _go(day + 1), icon: const Icon(Icons.chevron_right), tooltip: 'Next day'),
        ]),
      Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(18),
        elevation: .6,
        shadowColor: const Color(0x33101828),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Reading(at),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, box) => Semantics(
                label: 'Chart of heart rate, mean pressure, urine and drug support. The hours tab has the same numbers.',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => setState(() => _at = _IcuPainter.hourAt(d.localPosition.dx, box.maxWidth)),
                  onHorizontalDragEnd: (d) => (d.primaryVelocity ?? 0) < -200 ? _go(day + 1) : ((d.primaryVelocity ?? 0) > 200 ? _go(day - 1) : null),
                  child: CustomPaint(
                    size: Size(box.maxWidth, _IcuPainter.height),
                    painter: _IcuPainter(points, m.marks(day), from, at, DefaultTextStyle.of(context).style.fontFamily),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
      KitNote(Icons.touch_app_outlined, 'Tap the chart to read every value at that hour.${days > 1 ? ' Swipe for the next day.' : ''}'),
      if (m.kg == null) const KitNote(Icons.info_outline, 'Urine per kg and drug support need the weight. Add it from the menu.'),
    ]);
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.title, this.text);
  final String title, text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(spacing: 6, children: [
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
        ]),
      );
}

/// The tapped hour in numbers.
class _Reading extends StatelessWidget {
  const _Reading(this.at);
  final IcuPoint? at;
  @override
  Widget build(BuildContext context) {
    final p = at;
    if (p == null) return const SizedBox.shrink();
    final parts = [
      if (p.hr != null) 'HR ${icuNumber(p.hr)}',
      if (p.map != null) 'MAP ${icuNumber(p.map)}',
      if (p.spo2 != null) 'SpO₂ ${icuNumber(p.spo2)}%',
      if (p.urine != null) 'urine ${p.urine!.toStringAsFixed(1)} mL/kg/h',
      if (p.drain != null) 'drain ${icuNumber(p.drain)} mL',
      if (p.vis != null) 'VIS ${p.vis!.toStringAsFixed(1)}',
    ];
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: C.tonal, borderRadius: BorderRadius.circular(12)),
        child: Text.rich(
          TextSpan(text: '${icuClock(p.time)}  ', style: const TextStyle(fontWeight: FontWeight.w700), children: [
            TextSpan(text: parts.isEmpty ? 'No values' : parts.join(' · '), style: const TextStyle(fontWeight: FontWeight.w400)),
          ]),
          style: const TextStyle(fontSize: 14.5, color: C.tonalInk, height: 1.4, fontFeatures: tabular),
        ),
      ),
    );
  }
}

class _IcuPainter extends CustomPainter {
  _IcuPainter(this.points, this.marks, this.from, this.at, this.font);
  final List<IcuPoint> points;
  final List<(double, String)> marks;
  final DateTime from;
  final IcuPoint? at;
  final String? font;

  static const _left = 34.0, _right = 40.0, _top = 20.0, _plot = 64.0, _step = 104.0;
  static const height = _top + _step * 4 + 14;

  static double hourAt(double x, double width) => ((x - _left) / (width - _left - _right) * 24).clamp(0, 24);
  double _x(double hour, double width) => _left + (width - _left - _right) * hour / 24;

  void _text(Canvas c, String s, Offset at, {double size = 11.5, Color color = C.ink4, FontWeight weight = FontWeight.w400, double align = 0}) {
    final p = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontFamily: font, fontSize: size, color: color, fontWeight: weight, fontFeatures: tabular)),
        textDirection: TextDirection.ltr)
      ..layout();
    p.paint(c, Offset(at.dx - p.width * align, at.dy - p.height / 2));
    p.dispose();
  }

  void _dashed(Canvas c, Offset a, Offset b, Paint p) {
    final total = (b - a).distance, dir = total == 0 ? Offset.zero : (b - a) / total;
    for (var d = 0.0; d < total; d += 6) {
      c.drawLine(a + dir * d, a + dir * (d + 3).clamp(0, total), p);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final right = size.width - _right;
    final grid = Paint()..color = C.track;
    final dash = Paint()
      ..color = const Color(0xFF98A2B3)
      ..strokeWidth = 1;

    // Names of the events, each kept clear of the one before it.
    var free = 0.0;
    for (final (h, name) in marks) {
      final x = _x(h, size.width);
      for (var i = 0; i < 4; i++) {
        final top = _top + i * _step + 22;
        _dashed(canvas, Offset(x, top), Offset(x, top + _plot), dash);
      }
      final p = TextPainter(text: TextSpan(text: name, style: TextStyle(fontFamily: font, fontSize: 11.5, color: C.ink3)), textDirection: TextDirection.ltr)..layout();
      final start = (x - p.width / 2).clamp(0.0, size.width - p.width);
      if (start >= free) {
        p.paint(canvas, Offset(start, 0));
        free = start + p.width + 8;
      }
      p.dispose();
    }

    void panel(int i, String name, String unit, double? Function(IcuPoint) value,
        {required double least, required double most, double? floor, bool bars = false, double? limit}) {
      final head = _top + i * _step, top = head + 22, bottom = top + _plot;
      final known = [for (final p in points) if (value(p) != null) (p.hour, value(p)!)];
      _text(canvas, name, Offset(0, head + 8), size: 13, color: C.ink, weight: FontWeight.w700);
      final w = TextPainter(text: TextSpan(text: name, style: TextStyle(fontFamily: font, fontSize: 13, fontWeight: FontWeight.w700)), textDirection: TextDirection.ltr)..layout();
      _text(canvas, unit, Offset(w.width + 5, head + 8), size: 12.5, color: C.ink4);
      w.dispose();
      var lo = floor ?? least, hi = most;
      for (final (_, v) in known) {
        if (v > hi) hi = v;
        if (floor == null && v < lo) lo = v;
      }
      // Round numbers on the axis.
      final unitStep = hi - lo > 80 ? 20 : (hi - lo > 8 ? 10 : 1);
      if (floor == null) lo = (lo / unitStep).floor() * unitStep.toDouble();
      hi = (hi / unitStep).ceil() * unitStep.toDouble();
      double y(double v) => bottom - (v - lo) / (hi - lo) * _plot;
      for (final v in [lo, (lo + hi) / 2, hi]) {
        canvas.drawLine(Offset(_left, y(v)), Offset(right, y(v)), grid);
        _text(canvas, v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1), Offset(_left - 7, y(v)), align: 1);
      }
      if (known.isEmpty) {
        _text(canvas, 'No values this day', Offset((_left + right) / 2, (top + bottom) / 2), align: .5, size: 12.5);
        return;
      }
      if (bars) {
        final wide = ((right - _left) / 24 * .72).clamp(4.0, 22.0);
        for (final (h, v) in known) {
          final x = _x(h, size.width).clamp(_left + wide / 2, right - wide / 2);
          canvas.drawRRect(
              RRect.fromRectAndCorners(Rect.fromLTRB(x - wide / 2, y(v), x + wide / 2, bottom), topLeft: const Radius.circular(3), topRight: const Radius.circular(3)),
              Paint()..color = C.blue);
        }
      } else {
        final path = Path();
        double? before;
        for (final (h, v) in known) {
          // A gap of more than 3 hours is not joined: nothing is known there.
          before == null || h - before > 3 ? path.moveTo(_x(h, size.width), y(v)) : path.lineTo(_x(h, size.width), y(v));
          before = h;
        }
        canvas.drawPath(
            path,
            Paint()
              ..color = C.blue
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..strokeJoin = StrokeJoin.round);
        final (h, v) = known.last;
        canvas.drawCircle(Offset(_x(h, size.width), y(v)), 4, Paint()..color = C.blue);
        _text(canvas, icuNumber((v * 10).round() / 10), Offset(_x(h, size.width) + 9, y(v)), size: 13, color: C.ink, weight: FontWeight.w700);
      }
      if (limit != null && limit < hi) {
        final line = Paint()
          ..color = C.red
          ..strokeWidth = 1.4;
        _dashed(canvas, Offset(_left, y(limit)), Offset(right, y(limit)), line);
        _text(canvas, 'min $limit', Offset(right + 3, y(limit)), size: 11, color: C.red);
      }
    }

    panel(0, 'Heart rate', 'per min', (p) => p.hr, least: 60, most: 100);
    panel(1, 'Mean pressure', 'mmHg', (p) => p.map, least: 60, most: 90);
    panel(2, 'Urine', 'mL/kg/h', (p) => p.urine, least: 0, most: 1, floor: 0, bars: true, limit: .5);
    panel(3, 'VIS', 'drug support', (p) => p.vis, least: 0, most: 10, floor: 0);

    if (at case final p?) {
      final x = _x(p.hour, size.width);
      canvas.drawLine(
          Offset(x, _top + 22),
          Offset(x, _top + 3 * _step + 22 + _plot),
          Paint()
            ..color = C.ink
            ..strokeWidth = 1.2);
    }
    for (var h = 0; h <= 24; h += 6) {
      _text(canvas, icuClock(from.add(Duration(hours: h))), Offset(_x(h.toDouble(), size.width), height - 8), align: .5);
    }
  }

  @override
  bool shouldRepaint(_IcuPainter old) => true;
}
