import 'package:flutter/material.dart';

import '../../calc/scores.dart' show toNum;
import '../../data/icu.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show fmtDate, isoDate, toast;
import '../../widgets/kit.dart';
import 'flow_table.dart';
import 'icu_chart.dart';
import 'icu_model.dart';
import 'icu_sheets.dart';

/// The ICU flow sheet of one record: a page of its own on a phone, the right side of the record on a tablet.
class IcuView extends StatelessWidget {
  const IcuView({super.key, required this.model, this.subtitle, this.onBack, this.onUndo, this.onRead});
  final IcuModel model;
  final String? subtitle;
  final VoidCallback? onBack, onUndo;

  /// Reads the flow sheet from photos.
  final VoidCallback? onRead;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: model,
        builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          KitBar(
            title: 'ICU flow sheet',
            subtitle: subtitle,
            onBack: onBack,
            action: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(onPressed: onUndo, icon: const Icon(Icons.undo), tooltip: 'Undo'),
              if (model.started) _menu(context),
            ]),
          ),
          Expanded(child: model.started ? _Sheet(model: model) : const _NotStarted()),
          BottomActions(children: model.started ? _actions(context) : _begin()),
        ]),
      );

  List<Widget> _begin() => [
        if (onRead != null) FilledButton.icon(onPressed: onRead, icon: const Icon(Icons.photo_camera_outlined), label: const Text('Read the flow sheet')),
        onRead == null
            ? FilledButton(onPressed: model.start, child: const Text('Start by hand'))
            : SoftButton(label: 'Start by hand', onPressed: model.start),
      ];

  Widget _menu(BuildContext context) => PopupMenuButton<String>(
        tooltip: 'More about the ICU stay',
        icon: const Icon(Icons.more_vert),
        onSelected: (v) => switch (v) {
          'arrival' => _arrival(context, model),
          'left' => _discharge(context, model),
          'weight' => _weight(context, model),
          'drugs' => editIcuStrengths(context, model.icu!, model.setStrength),
          _ => onRead?.call(),
        },
        itemBuilder: (_) => [
          menuItem('arrival', Icons.login, 'ICU arrival'),
          menuItem('left', Icons.logout, 'Left the ICU'),
          menuItem('weight', Icons.monitor_weight_outlined, model.kg == null ? 'Weight for doses' : 'Weight for doses, ${icuNumber(model.kg)} kg'),
          menuItem('drugs', Icons.vaccines_outlined, 'Drug strengths'),
          if (onRead != null) menuItem('read', Icons.photo_camera_outlined, 'Read the flow sheet'),
        ],
      );

  /// One main action for each tab. Rows that wait for a check come first.
  List<Widget> _actions(BuildContext context) {
    final tab = model.tab, n = model.toCheck(tab);
    final (String label, VoidCallback onAdd) = switch (tab) {
      IcuTab.events => ('Add an event', () => _event(context, model, null)),
      IcuTab.labs => ('Add results', () => _lab(context, model, null)),
      IcuTab.fluids => ('Add shift totals', () => _shift(context, model, null)),
      _ => ('Add hour', () => _hour(context, model, null)),
    };
    return [
      if (n > 0)
        FilledButton(
          onPressed: () {
            model.confirmAll(tab);
            toast(context, n == 1 ? 'Confirmed.' : 'All $n confirmed.', action: 'Undo', onAction: onUndo);
          },
          child: Text(n == 1 ? 'I checked it, confirm' : 'I checked all $n, confirm'),
        ),
      if (n > 0)
        SoftButton(label: label, icon: Icons.add, onPressed: onAdd)
      else
        FilledButton.icon(onPressed: onAdd, icon: const Icon(Icons.add), label: Text(label)),
      if (tab == IcuTab.events && model.maybeVentilated && n == 0) SoftButton(label: 'Extubated now', onPressed: model.extubatedNow),
    ];
  }
}

// ---------------------------------------------------------------------- steps

Future<void> _arrival(BuildContext context, IcuModel m) async {
  final t = await editIcuTime(context, title: 'ICU arrival', time: m.arrival, note: 'Every hour of the flow sheet is counted from it.');
  if (t != null) m.setArrival(t);
}

Future<void> _discharge(BuildContext context, IcuModel m) async {
  final t = await editIcuTime(context, title: 'Left the ICU', time: m.discharge ?? DateTime.now(), note: 'The ICU stay is counted from the arrival to this time.');
  if (t != null) m.setDischarge(t);
}

Future<void> _weight(BuildContext context, IcuModel m) async {
  final before = toNum(m.data['weight_kg']);
  final answer = await kitSheet<String>(context, plain: false, builder: (_) => _WeightSheet(own: icuExact(m.ownWeight), before: before));
  if (answer != null) m.setWeight(toNum(answer));
}

Future<void> _hour(BuildContext context, IcuModel m, IcuRow? row) async {
  final r = await editIcuHour(context, reading: row ?? m.nextHour, icu: m.icu!, kg: m.kg, isNew: row == null);
  if (r != null) m.put(IcuTab.hours, row, r);
}

Future<void> _event(BuildContext context, IcuModel m, IcuRow? row) async {
  final r = await editIcuEvent(context, row);
  if (r != null) m.put(IcuTab.events, row, r);
}

Future<void> _lab(BuildContext context, IcuModel m, IcuRow? row) async {
  final r = await editIcuValues(context, title: 'Blood gas and labs', defs: icuLabDefs, row: row ?? {'t': fmtT(DateTime.now())}, timed: true);
  if (r != null) m.put(IcuTab.labs, row, r);
}

Future<void> _shift(BuildContext context, IcuModel m, IcuRow? row) async {
  final first = {'date': isoDate(m.arrival ?? DateTime.now()), 'shift': icuShifts.first};
  final r = await editIcuValues(context, title: 'Shift totals', defs: icuFluidDefs, row: row ?? first, timed: false);
  if (r != null) m.put(IcuTab.fluids, row, r);
}

class _WeightSheet extends StatefulWidget {
  const _WeightSheet({required this.own, required this.before});
  final String own;
  final double? before;
  @override
  State<_WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends State<_WeightSheet> {
  late final _box = TextEditingController(text: widget.own);

  @override
  void dispose() {
    _box.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KitSheetBody(
        footer: FilledButton(onPressed: () => Navigator.pop(context, _box.text.trim()), child: const Text('Save')),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const KitSheetTitle('Weight for doses'),
          KitField(
            label: 'Weight in the ICU, kg',
            controller: _box,
            autofocus: true,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            problem: outOfRange('weight', _box.text),
            under: outOfRange('weight', _box.text) ? 'Out of range' : null,
            onChanged: (_) => setState(() {}),
          ),
          KitNote(
              Icons.info_outline,
              widget.before == null
                  ? 'Doses, urine per kg and the VIS are worked out from it.'
                  : 'Leave it empty to use the weight before the operation, ${icuNumber(widget.before)} kg.'),
        ]),
      );
}

// ---------------------------------------------------------------------- pages

class _NotStarted extends StatelessWidget {
  const _NotStarted();
  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ExcludeSemantics(
              child: Row(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
                for (final up in [0.0, 10.0, 0.0])
                  Padding(padding: EdgeInsets.only(bottom: up), child: CustomPaint(size: const Size(54, 68), painter: _DashedSheet())),
              ]),
            ),
            const SizedBox(height: 22),
            const Text('No ICU record yet', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text('Photograph the flow sheet, or enter the hours yourself.\nVentilation, ICU hours, AKI and balance are then worked out.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, color: C.ink3, height: 1.5)),
          ]),
        ),
      );
}

class _DashedSheet extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = const Color(0xFFB3BCC9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(7)));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, d + 6), line);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedSheet old) => false;
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.model});
  final IcuModel model;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 640, side = wide ? 28.0 : 16.0;
        final tabs = KitSegments<IcuTab>(label: 'ICU flow sheet', choices: {for (final t in IcuTab.values) t: t.title}, value: model.tab, onChanged: model.show);
        return ListView(
          key: PageStorageKey('icu ${model.tab.name}'),
          padding: EdgeInsets.fromLTRB(side, 4, side, listEnd),
          children: [
            wide ? Align(alignment: Alignment.centerLeft, child: SizedBox(width: 560, child: tabs)) : tabs,
            const SizedBox(height: 12),
            ..._missing(context),
            ...switch (model.tab) {
              IcuTab.hours => _hours(context, wide),
              IcuTab.chart => [IcuChart(model: model)],
              IcuTab.events => _events(context),
              IcuTab.labs => _labs(context, wide),
              IcuTab.fluids => _fluids(context),
            },
          ],
        );
      });

  /// What everything else is counted from.
  List<Widget> _missing(BuildContext context) => [
        if (model.arrival == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: KitCaution(
              title: 'When did the patient arrive in the ICU?',
              text: 'Every hour and every total is counted from it.',
              action: SoftButton(label: 'Set the arrival', small: true, onPressed: () => _arrival(context, model)),
            ),
          )
        else if (model.arrivalToCheck)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: KitCaution(
              title: 'Arrived ${icuDay(model.arrival!)}, ${icuClock(model.arrival!)}?',
              text: 'This time was read from the sheet, and every hour is counted from it.',
              action: Wrap(spacing: 8, runSpacing: 8, children: [
                SoftButton(label: 'Yes, confirm', small: true, onPressed: model.confirmArrival),
                TextButton(onPressed: () => _arrival(context, model), child: const Text('Change')),
              ]),
            ),
          ),
      ];

  Widget _empty(String title, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
        child: Column(spacing: 6, children: [
          Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
        ]),
      );

  // ---------- hours ----------

  static String _support(Object? v, bool wide) =>
      switch (v) { 'Ventilator' => 'Vent', 'Oxygen' => wide ? 'Oxygen' : 'O₂', 'Room air' => wide ? 'Room air' : 'Air', _ => '' };

  List<Widget> _hours(BuildContext context, bool wide) {
    final rows = model.hours, kg = model.kg, sheet = model.icu!;
    final drugs = [for (final d in icuDrugs) if (rows.any((r) => (toNum((r['drugs'] as Map?)?[d.key]) ?? 0) > 0)) d];
    (String, bool) plain(String k, IcuRow r) => (icuNumber(r[k]), outOfRange(k, r[k]));
    return [
      _Totals(model),
      const SizedBox(height: 12),
      if (rows.isEmpty)
        _empty('No hours yet', 'Add one for each column of the flow sheet.')
      else ...[
        FlowTable(
          corner: 'Time',
          labels: [
            'HR', 'BP', 'MAP', 'SpO₂', 'GCS', 'Support', 'RBS', 'Urine', 'mL/kg/h', 'Drain',
            for (final d in drugs) '${d.name.split(' ').first} mL/h',
            if (drugs.isNotEmpty) 'VIS',
          ],
          columns: [
            for (final r in rows)
              () {
                final t = parseT(r['t'])!, after = model.hoursAfterArrival(t), urine = toNum(r['urine']);
                final rate = urine == null || kg == null ? null : urine / kg, vis = visOf(sheet, r, kg);
                return FlowColumn(
                  head: icuClock(t),
                  sub: after == null ? icuDay(t) : (after < 0 ? 'before' : '+${icuNumber(after)} h'),
                  toCheck: r['ok'] == false,
                  onTap: () => _hour(context, model, r),
                  cells: [
                    plain('hr', r),
                    (
                      r['sbp'] == null && r['dbp'] == null ? '' : '${icuNumber(r['sbp'])}/${icuNumber(r['dbp'])}',
                      outOfRange('sbp', r['sbp']) || outOfRange('dbp', r['dbp'])
                    ),
                    (mapOf(r)?.toString() ?? '', false),
                    plain('spo2', r),
                    (gcsOf(r) ?? '', outOfRange('e', r['e']) || outOfRange('m', r['m'])),
                    (_support(r['support'], wide), false),
                    plain('rbs', r),
                    plain('urine', r),
                    (rate?.toStringAsFixed(1) ?? '', rate != null && rate < .5),
                    plain('drain', r),
                    for (final d in drugs) (icuNumber((r['drugs'] as Map?)?[d.key]), outOfRange('drug', (r['drugs'] as Map?)?[d.key])),
                    if (drugs.isNotEmpty) (vis == null ? '' : icuNumber((vis * 10).round() / 10), false),
                  ],
                );
              }(),
          ],
        ),
        KitNote(
            Icons.touch_app_outlined,
            'Tap an hour to change it. Red is out of the usual range, or urine under 0.5 mL/kg/h.'
            '${model.toCheck(IcuTab.hours) > 0 ? ' Amber was read from the sheet and waits for your check.' : ''}'),
      ],
      if (kg == null) const KitNote(Icons.info_outline, 'Doses, urine per kg and the VIS need the weight. Add it from the menu.'),
    ];
  }

  // ---------- events ----------

  List<Widget> _events(BuildContext context) {
    final rows = model.events.reversed.toList(), arrival = model.arrival, left = model.discharge;
    final episodes = ventEpisodes(model.icu!);
    String when(DateTime t) => '${icuDay(t)}, ${icuClock(t)}';
    String more(IcuRow e) {
      if (e['type'] == 'blood') {
        final n = toNum(e['units']) ?? 1;
        return '${icuNumber(n)} ${n == 1 ? 'unit' : 'units'}';
      }
      if (e['type'] == 'extubated') {
        final h = episodes.where((v) => v.end == parseT(e['t'])).firstOrNull?.hours;
        if (h != null) return 'after ${icuNumber((h * 10).round() / 10)} hours';
      }
      return '';
    }

    return [
      KitGroup(children: [
        KitRow(
            title: 'Left the ICU',
            detail: left == null ? 'Not yet, or not entered' : when(left),
            trailing: rowArrow,
            onTap: () => _discharge(context, model)),
        for (final e in rows)
          KitRow(
            title: e['type'] == 'blood' ? 'Blood given, ${e['product'] ?? 'PRBC'}' : icuEventTypes[e['type']] ?? '${e['type']}',
            detail: [when(parseT(e['t'])!), more(e), '${e['note'] ?? ''}'].where((s) => s.isNotEmpty).join(' · '),
            detailWidget: e['ok'] == false ? const DotWord('To check', C.warn) : null,
            trailing: rowArrow,
            onTap: () => _event(context, model, e),
          ),
        KitRow(
            title: 'Arrived in the ICU',
            detail: arrival == null ? 'Not entered yet' : '${when(arrival)} · every hour is counted from here',
            trailing: rowArrow,
            onTap: () => _arrival(context, model)),
      ]),
      const KitNote(Icons.info_outline,
          'Ventilation hours run from the arrival or an intubation to the extubation. Without these events they come from the support of each hour.'),
    ];
  }

  // ---------- labs ----------

  List<Widget> _labs(BuildContext context, bool wide) {
    final rows = model.labs;
    final defs = [for (final d in icuLabDefs) if (rows.any((r) => r[d.$1] != null)) d];
    final results = rows.isEmpty
        ? _empty('No results yet', 'Blood gases and labs stand here side by side.')
        : FlowTable(
            corner: 'Time',
            labels: [for (final d in defs) d.$2.split(' ').first],
            columns: [
              for (final r in rows)
                FlowColumn(
                  head: icuClock(parseT(r['t'])!),
                  sub: icuDay(parseT(r['t'])!),
                  toCheck: r['ok'] == false,
                  onTap: () => _lab(context, model, r),
                  cells: [for (final d in defs) (icuExact(r[d.$1]), outOfRange(d.$1, r[d.$1]))],
                ),
            ],
          );
    final fixed = _fixedHours();
    final note = KitNote(Icons.info_outline,
        'The reading nearest to each hour: within 30 minutes up to 2 h, 1 hour up to 12 h, 2 hours after that. Totals run from the arrival.');
    if (fixed == null) return [results];
    return wide
        ? [
            Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 16, children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const KitHeading('Results'), results])),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const KitHeading('At fixed hours after arrival'), fixed, note])),
            ]),
          ]
        : [results, const KitHeading('At fixed hours after arrival'), fixed, note];
  }

  /// What research tables report. Null before there is anything to show.
  Widget? _fixedHours() {
    if (model.arrival == null || model.hours.isEmpty) return null;
    final at = [for (final h in icuTimePoints) snapshotAt(model.data, h)];
    String whole(double? v) => v == null ? '' : icuNumber((v * 10).round() / 10);
    final rows = <(String, String Function(IcuSnapshot))>[
      ('HR', (p) => icuNumber(p.hr)),
      ('MAP', (p) => p.map?.toString() ?? ''),
      ('SpO₂', (p) => icuNumber(p.spo2)),
      ('Support', (p) => _support(p.support, false)),
      ('Lactate', (p) => p.lactate == null ? '' : icuExact(p.lactate)),
      ('Urine mL/kg/h', (p) => p.urineRate?.toStringAsFixed(1) ?? ''),
      ('Urine, total', (p) => whole(p.cumUrine)),
      ('Drain, total', (p) => whole(p.cumDrain)),
      ('VIS', (p) => whole(p.vis)),
    ].where((r) => at.any((p) => r.$2(p).isNotEmpty)).toList();
    // Later hours only once the stay has reached them.
    final shown = [for (final p in at) if (rows.any((r) => r.$2(p).isNotEmpty)) p];
    return FlowTable(
      corner: 'Hours after',
      columnWidth: 50,
      labels: [for (final r in rows) r.$1],
      columns: [for (final p in shown) FlowColumn(head: '${p.hour} h', sub: p.at == null ? null : icuClock(p.at!), cells: [for (final r in rows) (r.$2(p), false)])],
    );
  }

  // ---------- fluids ----------

  List<Widget> _fluids(BuildContext context) {
    final rows = model.fluids;
    if (rows.isEmpty) return [_empty('No shift totals yet', 'Enter what went in and out in each shift: 07–15, 15–22 and 22–07.')];
    const lines = [('in_iv', 'IV in'), ('in_blood', 'Blood in'), ('in_oral', 'Oral in'), ('out_urine', 'Urine out'), ('out_drain', 'Drain out'), ('out_other', 'Other out')];
    double sum(Iterable<IcuRow> of, String k) => of.fold(0, (a, r) => a + (toNum(r[k]) ?? 0));
    double balance(Iterable<IcuRow> of) => lines.fold(0, (a, l) => l.$1.startsWith('in') ? a + sum(of, l.$1) : a - sum(of, l.$1));
    String signed(double v) => '${v > 0 ? '+' : ''}${icuNumber(v)}';
    final dates = {for (final r in rows) '${r['date']}'}.toList();
    var running = 0.0;
    return [
      FlowTable(
        corner: 'Shift, mL',
        columnWidth: 66,
        lastBold: true,
        labels: [for (final l in lines) l.$2, 'Balance'],
        columns: [
          for (final (i, date) in dates.indexed) ...[
            for (final r in rows.where((r) => '${r['date']}' == date))
              FlowColumn(
                head: '${r['shift'] ?? ''}',
                sub: DateTime.tryParse(date) == null ? date : icuDay(DateTime.parse(date)),
                toCheck: r['ok'] == false,
                onTap: () => _shift(context, model, r),
                cells: [for (final l in lines) (icuNumber(r[l.$1]), false), (signed(balance([r])), false)],
              ),
            () {
              final day = rows.where((r) => '${r['date']}' == date).toList();
              return FlowColumn(
                  head: 'Day ${i + 1}', sub: 'total', strong: true, cells: [for (final l in lines) (icuNumber(sum(day, l.$1)), false), (signed(balance(day)), false)]);
            }(),
          ],
        ],
      ),
      const KitNote(Icons.info_outline, 'The balance is worked out: everything in, minus everything out.'),
      if (dates.length > 1) ...[
        const KitHeading('Balance so far'),
        KitGroup(children: [
          for (final (i, date) in dates.indexed)
            KitRow(title: 'Day ${i + 1}', detail: fmtDate(date), value: '${signed(running += balance(rows.where((r) => '${r['date']}' == date)))} mL'),
        ]),
      ],
    ];
  }
}

/// The six numbers of the stay.
class _Totals extends StatelessWidget {
  const _Totals(this.model);
  final IcuModel model;

  @override
  Widget build(BuildContext context) {
    final s = model.summary, day1 = s.cumulativeBalance(1);
    String one(double? v) => v == null ? '–' : icuNumber((v * 10).round() / 10);
    return KitStats([
      ('Ventilation', s.ventOngoing == true ? 'Ongoing' : one(s.ventHours), s.ventHours == null ? '' : 'h'),
      ('ICU stay', one(s.icuHours), s.icuHours == null ? '' : 'h'),
      ('Max VIS', one(s.visMax), ''),
      ('AKI (KDIGO)', s.akiStage == null ? '–' : (s.akiStage == 0 ? 'None' : 'Stage ${s.akiStage}'), ''),
      ('Peak lactate', s.peakLactate == null ? '–' : icuExact(s.peakLactate), ''),
      ('Day 1 balance', day1 == null ? '–' : '${day1 > 0 ? '+' : ''}${icuNumber(day1)}', day1 == null ? '' : 'mL'),
    ]);
  }
}
