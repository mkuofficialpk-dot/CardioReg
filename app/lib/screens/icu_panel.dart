// ICU stay panel inside the record (section "ICU stay"). All data lives in record.data['_icu'];
// every change goes back through the record's normal save, so undo, autosave, audit and backup all apply.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../calc/scores.dart' show toNum;
import '../data/icu.dart';
import '../data/prefs.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Unit-wide default strengths (Settings › ICU drugs). New stays copy them; old stays keep their own.
Future<Map<String, double>> unitStrengths() async {
  try {
    final raw = await Prefs.get('icu_strengths');
    if (raw == null) return defaultStrengths();
    final m = (jsonDecode(raw) as Map).map((k, v) => MapEntry(k.toString(), (v as num).toDouble()));
    return defaultStrengths(m);
  } catch (_) {
    return defaultStrengths();
  }
}

String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
String _dayHm(DateTime t) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${t.day} ${m[t.month - 1]} ${_hm(t)}';
}

String _n(Object? v) {
  final n = toNum(v);
  if (n == null) return v?.toString() ?? '';
  return n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(n.abs() < 1 ? 3 : 1);
}

Object? _num(String s) {
  final n = toNum(s.trim());
  if (n == null) return null;
  return n == n.roundToDouble() && !s.contains('.') ? n.toInt() : n;
}

Future<DateTime?> pickDateTime(BuildContext context, DateTime? initial) async {
  final init = initial ?? DateTime.now();
  final d = await showDatePicker(
      context: context, initialDate: init, firstDate: DateTime(2000), lastDate: DateTime.now().add(const Duration(days: 30)));
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(init),
    builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!),
  );
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

class IcuPanel extends StatefulWidget {
  const IcuPanel({super.key, required this.data, required this.onChanged, this.onImport, this.showConfirmAll = true});
  final Map<String, Object?> data;
  final ValueChanged<Map<String, Object?>?> onChanged;
  final VoidCallback? onImport; // Import from Claude (flow-sheet photos), same path as the rest of the record

  /// The "I checked all — confirm" button on each tab. The capture module turns it off and shows its own, which
  /// leaves rows flagged red for their own look.
  final bool showConfirmAll;
  @override
  State<IcuPanel> createState() => _IcuPanelState();
}

class _IcuPanelState extends State<IcuPanel> {
  String tab = 'Hourly';

  Map<String, Object?>? get icu => icuOf(widget.data);
  double? get kg => icuWeight(widget.data);

  Map<String, Object?> _copy() => (jsonDecode(jsonEncode(icu ?? {})) as Map).cast<String, Object?>();

  void _update(void Function(Map<String, Object?> m) change) {
    final m = _copy();
    change(m);
    widget.onChanged(m);
  }

  List<Map<String, Object?>> _rows(Map<String, Object?> m, String k) =>
      [for (final e in (m[k] as List?) ?? const []) (e as Map).cast<String, Object?>()];

  Future<void> _start() async {
    final s = await unitStrengths();
    widget.onChanged({
      'strengths': s,
      'readings': <Object?>[],
      'events': <Object?>[],
      'labs': <Object?>[],
      'fluids': <Object?>[],
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = icu;
    if (m == null) {
      return Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.monitor_heart_outlined, color: C.blue, size: 28),
            SizedBox(width: 12),
            Expanded(child: Text('ICU flow sheet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
          ]),
          const SizedBox(height: 8),
          const Text(
              'Record the ICU stay hour by hour, like the paper flow sheet. Ventilation hours, ICU hours, AKI, '
              'drains and inotrope scores are then worked out and filled in for you.',
              style: TextStyle(fontSize: 15, color: C.ink2, height: 1.45)),
          const SizedBox(height: 16),
          Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton.icon(onPressed: _start, icon: const Icon(Icons.add), label: const Text('Start ICU record')),
            if (widget.onImport != null)
              OutlinedButton.icon(
                  onPressed: widget.onImport, icon: const Icon(Icons.content_paste_go_outlined), label: const Text('Read flow sheet with Claude')),
          ]),
        ]),
      );
    }
    final s = summarise(widget.data);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _header(m),
      const SizedBox(height: 14),
      _summary(s),
      const SizedBox(height: 16),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Segmented(
          options: const ['Hourly', 'Chart', 'Time points', 'Events', 'Labs', 'Fluids', 'Drugs'],
          value: tab,
          clearable: false,
          onChanged: (v) => setState(() => tab = v ?? tab),
        ),
      ),
      const SizedBox(height: 14),
      switch (tab) {
        'Events' => _events(m, s),
        'Labs' => _labs(m),
        'Fluids' => _fluids(m, s),
        'Drugs' => _drugs(m),
        'Chart' => IcuChart(data: widget.data),
        'Time points' => _timePoints(m),
        _ => _hourly(m),
      },
    ]);
  }

  // ---------- header: arrival, discharge, weight ----------

  Widget _header(Map<String, Object?> m) {
    final arrival = parseT(m['arrival']), discharge = parseT(m['discharge']);
    final ownW = toNum(m['weight']), preW = toNum(widget.data['weight_kg']);
    Widget timeBox(String label, DateTime? t, String key, {bool important = false}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2)),
            const SizedBox(height: 6),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                alignment: Alignment.centerLeft,
                side: BorderSide(color: important && t == null ? C.amber : C.borderStrong, width: important && t == null ? 2 : 1),
                backgroundColor: important && t == null ? C.amberSoft : null,
              ),
              onPressed: () async {
                final v = await pickDateTime(context, t ?? (key == 'discharge' ? arrival : null));
                if (v != null) {
                  _update((x) {
                    x[key] = fmtT(v);
                    if (key == 'arrival') x.remove('arrival_ok');
                  });
                }
              },
              icon: const Icon(Icons.schedule, size: 20),
              label: Text(t == null ? 'Set time' : _dayHm(t), style: const TextStyle(fontSize: 16, fontFeatures: tabular)),
            ),
          ]),
        );
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          timeBox('ICU arrival', arrival, 'arrival', important: true),
          const SizedBox(width: 12),
          timeBox('Left ICU', discharge, 'discharge'),
        ]),
        if (arrival != null && m['arrival_ok'] == false)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
              decoration: BoxDecoration(color: C.amberSoft, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.amber)),
              child: Row(children: [
                const Expanded(
                    child: Text('Arrival time was read from the sheet. Check it — every ICU hour depends on it.',
                        style: TextStyle(fontSize: 13, color: C.amberInk))),
                TextButton(onPressed: () => _update((x) => x.remove('arrival_ok')), child: const Text('Confirm')),
              ]),
            ),
          ),
        if (arrival == null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Set the arrival time first — every ICU hour (+1 h, +6 h, +24 h) is counted from it.',
                style: TextStyle(fontSize: 13, color: C.amberInk)),
          ),
        const SizedBox(height: 14),
        Row(children: [
          const Icon(Icons.monitor_weight_outlined, color: C.ink3, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              ownW != null
                  ? 'Weight for doses: ${_n(ownW)} kg'
                  : preW != null
                      ? 'Weight for doses: ${_n(preW)} kg (pre-op weight)'
                      : 'No weight yet — needed for drug doses and urine mL/kg/h',
              style: TextStyle(fontSize: 14, color: kg == null ? C.amberInk : C.ink2),
            ),
          ),
          TextButton(
            onPressed: () async {
              final v = await _askNumber(context, 'Weight in ICU (kg)', ownW, hint: preW == null ? null : 'Leave empty to use the pre-op weight');
              if (v == null) return;
              _update((x) => v.isEmpty ? x.remove('weight') : x['weight'] = _num(v));
            },
            child: Text(ownW == null ? 'Change' : 'Edit'),
          ),
        ]),
      ]),
    );
  }

  // ---------- summary ----------

  Widget _summary(IcuSummary s) {
    String h(double? v) => v == null ? '—' : '${_n(v)} h';
    final tiles = <(String, String, String?)>[
      ('Ventilation', s.ventOngoing == true ? 'ongoing' : h(s.ventHours), s.reintubated == true ? 're-intubated' : null),
      ('ICU stay', h(s.icuHours), null),
      ('Max VIS', s.visMax == null ? '—' : _n(s.visMax), s.inotropeHours == null ? null : '${_n(s.inotropeHours)} h on drugs'),
      ('AKI (KDIGO)', s.akiStage == null ? '—' : s.akiStage == 0 ? 'none' : 'stage ${s.akiStage}', null),
      ('Peak lactate', s.peakLactate == null ? '—' : _n(s.peakLactate), null),
      ('Balance day 1', s.cumulativeBalance(1) == null ? '—' : '${s.cumulativeBalance(1)! > 0 ? '+' : ''}${_n(s.cumulativeBalance(1))} mL', null),
    ];
    return Wrap(spacing: 10, runSpacing: 10, children: [
      for (final t in tiles)
        Container(
          width: 150,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: const Color(0x73E0E7FF), borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.$1, style: const TextStyle(fontSize: 12, color: C.autoInk, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text(t.$2, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, fontFeatures: tabular)),
            if (t.$3 != null) Text(t.$3!, style: const TextStyle(fontSize: 12, color: C.ink3)),
          ]),
        ),
    ]);
  }

  Widget _toolbar(List<Widget> left, {int unchecked = 0, VoidCallback? onConfirmAll}) => Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...left,
          if (unchecked > 0 && widget.showConfirmAll)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: C.amberInk, side: const BorderSide(color: C.amber)),
              onPressed: onConfirmAll,
              icon: const Icon(Icons.done_all, size: 20),
              label: Text('I checked all $unchecked — confirm'),
            ),
        ],
      );

  void _confirmAll(String list) => _update((x) => x[list] = _rows(x, list).map((r) => {...r, 'ok': true}).toList());

  // ---------- hourly grid ----------

  Widget _hourly(Map<String, Object?> m) {
    final rs = sortedByTime(_rows(m, 'readings'));
    final arrival = parseT(m['arrival']);
    final usedDrugs = icuDrugs.where((d) => rs.any((r) => (toNum((r['drugs'] as Map?)?[d.key]) ?? 0) > 0)).toList();
    final unchecked = rs.where((r) => r['ok'] == false).length;

    final rowDefs = <(String, String Function(Map<String, Object?>), bool Function(Map<String, Object?>))>[
      ('HR', (r) => _n(r['hr']), (r) => outOfRange('hr', r['hr'])),
      ('BP', (r) => r['sbp'] == null && r['dbp'] == null ? '' : '${_n(r['sbp'])}/${_n(r['dbp'])}',
          (r) => outOfRange('sbp', r['sbp']) || outOfRange('dbp', r['dbp'])),
      ('MAP', (r) => mapOf(r)?.toString() ?? '', (_) => false),
      ('SpO₂', (r) => _n(r['spo2']), (r) => outOfRange('spo2', r['spo2'])),
      ('GCS', (r) => gcsOf(r) ?? '', (r) => outOfRange('e', r['e']) || outOfRange('m', r['m'])),
      ('Support', (r) => switch (r['support']) { 'Ventilator' => 'Vent', 'Oxygen' => 'O₂', 'Room air' => 'RA', _ => '' }, (_) => false),
      ('RBS', (r) => _n(r['rbs']), (r) => outOfRange('rbs', r['rbs'])),
      ('Urine', (r) => _n(r['urine']), (r) => outOfRange('urine', r['urine'])),
      ('mL/kg/h', (r) {
        final u = toNum(r['urine']);
        return u == null || kg == null ? '' : (u / kg!).toStringAsFixed(1);
      }, (r) {
        final u = toNum(r['urine']);
        return u != null && kg != null && u / kg! < 0.5;
      }),
      ('Drain', (r) => _n(r['drain']), (r) => outOfRange('drain', r['drain'])),
      for (final d in usedDrugs)
        ('${d.name.split(' ').first} mL/h', (r) => _n((r['drugs'] as Map?)?[d.key]), (r) => outOfRange('drug', (r['drugs'] as Map?)?[d.key])),
      if (usedDrugs.isNotEmpty) ('VIS', (r) => visOf(m, r, kg) == null ? '' : _n(visOf(m, r, kg)), (_) => false),
    ];

    const cw = 74.0, rh = 40.0, lw = 104.0;
    Widget cell(String text, {Color? bg, Color ink = C.ink, bool bold = false, double w = cw}) => Container(
          width: w,
          height: rh,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, border: const Border(bottom: BorderSide(color: C.divider))),
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: ink, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, fontFeatures: tabular)),
        );

    final grid = rs.isEmpty
        ? Panel(
            child: Text(
                arrival == null ? 'Set the ICU arrival time, then add the first hour.' : 'No hours yet. Tap “Add hour” for each column of the flow sheet.',
                style: const TextStyle(fontSize: 15, color: C.ink3)),
          )
        : Container(
            decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.border)),
            clipBehavior: Clip.antiAlias,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                color: C.muted,
                child: Column(children: [
                  cell('Time', w: lw, bold: true, bg: C.muted, ink: C.ink2),
                  for (final rd in rowDefs) cell(rd.$1, w: lw, bg: C.muted, ink: C.ink2),
                ]),
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final r in rs)
                      InkWell(
                        onTap: () => _editReading(m, r),
                        child: Column(children: [
                          () {
                            final t = parseT(r['t'])!;
                            final off = arrival == null ? null : t.difference(arrival).inMinutes / 60;
                            return Container(
                              width: cw,
                              height: rh,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                  color: r['ok'] == false ? C.amberChip : C.blueSoft, border: const Border(bottom: BorderSide(color: C.divider))),
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                Text(_hm(t), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: tabular)),
                                if (off != null)
                                  Text('+${_n(off)} h', style: const TextStyle(fontSize: 11, color: C.ink3, fontFeatures: tabular)),
                              ]),
                            );
                          }(),
                          for (final rd in rowDefs)
                            () {
                              final bad = rd.$3(r);
                              return cell(rd.$2(r),
                                  bg: bad ? C.redSoft : (r['ok'] == false ? C.amberSoft : null), ink: bad ? C.red : C.ink);
                            }(),
                        ]),
                      ),
                  ]),
                ),
              ),
            ]),
          );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _toolbar([
        FilledButton.icon(
          onPressed: () {
            final last = rs.isEmpty ? null : parseT(rs.last['t']);
            final next = last?.add(const Duration(hours: 1)) ?? arrival?.add(const Duration(hours: 1)) ?? DateTime.now();
            final prevSupport = rs.isEmpty ? 'Ventilator' : rs.last['support'];
            final prevDrugs = rs.isEmpty ? <String, Object?>{} : {...((rs.last['drugs'] as Map?) ?? const {})};
            _editReading(m, {'t': fmtT(next), 'support': prevSupport, 'drugs': prevDrugs}, isNew: true);
          },
          icon: const Icon(Icons.add),
          label: const Text('Add hour'),
        ),
        if (widget.onImport != null)
          OutlinedButton.icon(
              onPressed: widget.onImport, icon: const Icon(Icons.content_paste_go_outlined), label: const Text('Read flow sheet with Claude')),
      ], unchecked: unchecked, onConfirmAll: () => _confirmAll('readings')),
      const SizedBox(height: 12),
      grid,
      if (rs.isNotEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('Tap a column to edit that hour. Red = outside the usual range (check it). '
              'Amber = read automatically, still to check.',
              style: TextStyle(fontSize: 13, color: C.ink3)),
        ),
    ]);
  }

  Future<void> _editReading(Map<String, Object?> m, Map<String, Object?> r, {bool isNew = false}) async {
    final res = await showModalBottomSheet<Map<String, Object?>?>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _ReadingSheet(reading: r, icu: m, kg: kg, isNew: isNew),
    );
    if (res == null || !mounted) return;
    _update((x) {
      final list = _rows(x, 'readings')..removeWhere((e) => e['t'] == r['t'] && !isNew);
      if (res['_delete'] != true) list.add(res);
      x['readings'] = sortedByTime(list);
    });
  }

  // ---------- time points ----------

  Widget _timePoints(Map<String, Object?> m) {
    if (parseT(m['arrival']) == null) {
      return const Panel(child: Text('Set the ICU arrival time to see values at 0, 1, 2, 6, 12, 24, 48 and 72 h.',
          style: TextStyle(fontSize: 15, color: C.ink3)));
    }
    final snaps = [for (final h in icuTimePoints) snapshotAt(widget.data, h)];
    String f(double? v, [int dp = 1]) => v == null ? '' : v.toStringAsFixed(dp);
    final rowDefs = <(String, String Function(IcuSnapshot))>[
      ('Reading at', (p) => p.at == null ? '' : _hm(p.at!)),
      ('HR', (p) => _n(p.hr)),
      ('MAP', (p) => p.map?.toString() ?? ''),
      ('SpO₂', (p) => _n(p.spo2)),
      ('Support', (p) => switch (p.support) { 'Ventilator' => 'Vent', 'Oxygen' => 'O₂', 'Room air' => 'RA', _ => '' }),
      ('VIS', (p) => p.vis == null ? '' : _n(p.vis)),
      ('Urine mL/kg/h', (p) => f(p.urineRate, 2)),
      ('Urine total mL', (p) => p.cumUrine == null ? '' : _n(p.cumUrine)),
      ('Drain total mL', (p) => p.cumDrain == null ? '' : _n(p.cumDrain)),
      ('Lactate', (p) => p.lactate == null ? '' : _n(p.lactate)),
    ];
    const cw = 64.0, rh = 38.0, lw = 118.0;
    Widget cell(String t, {double w = cw, Color? bg, bool bold = false, Color ink = C.ink}) => Container(
          width: w,
          height: rh,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, border: const Border(bottom: BorderSide(color: C.divider))),
          child: Text(t, style: TextStyle(fontSize: 13, color: ink, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, fontFeatures: tabular)),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.border)),
        clipBehavior: Clip.antiAlias,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Column(children: [
            cell('Hours after arrival', w: lw, bg: C.muted, bold: true, ink: C.ink2),
            for (final r in rowDefs) cell(r.$1, w: lw, bg: C.muted, ink: C.ink2),
          ]),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final p in snaps)
                  Column(children: [
                    cell('${p.hour} h', bg: C.blueSoft, bold: true),
                    for (final r in rowDefs) cell(r.$2(p)),
                  ]),
              ]),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      const Text('Each column uses the reading nearest that hour (±30 min up to 2 h, ±1 h up to 12 h, ±2 h after). '
          'Totals run from ICU arrival. The same table, for every patient, is in Export › ICU research data.',
          style: TextStyle(fontSize: 13, color: C.ink3)),
    ]);
  }

  // ---------- events ----------

  Widget _events(Map<String, Object?> m, IcuSummary s) {
    final es = sortedByTime(_rows(m, 'events'));
    final unchecked = es.where((e) => e['ok'] == false).length;
    String detail(Map<String, Object?> e) => switch (e['type']) {
          'blood' => '${_n(e['units'] ?? 1)} unit(s) ${e['product'] ?? 'PRBC'}',
          _ => (e['note'] ?? '').toString(),
        };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _toolbar([
        if (s.ventOngoing == true || (s.ventOngoing == null && es.isEmpty))
          FilledButton.icon(
            onPressed: () => _update((x) => x['events'] = [..._rows(x, 'events'), {'t': fmtT(DateTime.now()), 'type': 'extubated', 'ok': true}]),
            icon: const Icon(Icons.air),
            label: const Text('Extubated now'),
          ),
        OutlinedButton.icon(onPressed: () => _editEvent(null), icon: const Icon(Icons.add), label: const Text('Add event')),
      ], unchecked: unchecked, onConfirmAll: () => _confirmAll('events')),
      const SizedBox(height: 12),
      if (es.isEmpty)
        const Panel(
            child: Text('No events yet. Add intubation / extubation times, blood given, return to theatre or arrhythmias.',
                style: TextStyle(fontSize: 15, color: C.ink3)))
      else
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final e in es)
              ListTile(
                tileColor: e['ok'] == false ? C.amberSoft : null,
                leading: Icon(
                    switch (e['type']) {
                      'intubated' || 'reintubated' => Icons.masks_outlined,
                      'extubated' => Icons.air,
                      'blood' => Icons.bloodtype_outlined,
                      'theatre' => Icons.local_hospital_outlined,
                      'arrhythmia' => Icons.monitor_heart_outlined,
                      _ => Icons.event_note_outlined,
                    },
                    color: C.blue),
                title: Text(icuEventTypes[e['type']] ?? '${e['type']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text([_dayHm(parseT(e['t'])!), if (detail(e).isNotEmpty) detail(e)].join(' · ')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editEvent(e),
              ),
          ]),
        ),
    ]);
  }

  Future<void> _editEvent(Map<String, Object?>? e) async {
    final res = await showModalBottomSheet<Map<String, Object?>?>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.surface,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _EventSheet(event: e),
    );
    if (res == null || !mounted) return;
    _update((x) {
      final list = _rows(x, 'events');
      if (e != null) list.removeWhere((y) => jsonEncode(y) == jsonEncode(e));
      if (res['_delete'] != true) list.add(res);
      x['events'] = sortedByTime(list);
    });
  }

  // ---------- labs ----------

  static const labDefs = <(String, String)>[
    ('ph', 'pH'), ('pco2', 'pCO₂ mmHg'), ('po2', 'pO₂ mmHg'), ('hco3', 'HCO₃ mmol/L'), ('be', 'BE'), ('lactate', 'Lactate mmol/L'),
    ('na', 'Na'), ('k', 'K'), ('hb', 'Hb g/dL'), ('creatinine', 'Creatinine mg/dL'), ('urea', 'Urea mg/dL'),
    ('tlc', 'TLC ×10⁹/L'), ('plt', 'Platelets ×10⁹/L'),
  ];

  Widget _labs(Map<String, Object?> m) {
    final ls = sortedByTime(_rows(m, 'labs'));
    final unchecked = ls.where((e) => e['ok'] == false).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _toolbar([
        OutlinedButton.icon(
          onPressed: () => _editForm(title: 'ABG / labs', defs: labDefs, row: {'t': fmtT(DateTime.now())}, list: 'labs', timed: true),
          icon: const Icon(Icons.add),
          label: const Text('Add ABG / labs'),
        ),
      ], unchecked: unchecked, onConfirmAll: () => _confirmAll('labs')),
      const SizedBox(height: 12),
      if (ls.isEmpty)
        const Panel(child: Text('No ABGs or labs yet.', style: TextStyle(fontSize: 15, color: C.ink3)))
      else
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final l in ls)
              ListTile(
                tileColor: l['ok'] == false ? C.amberSoft : null,
                title: Text(_dayHm(parseT(l['t'])!), style: const TextStyle(fontWeight: FontWeight.w600, fontFeatures: tabular)),
                subtitle: Text(
                  [for (final d in labDefs) if (l[d.$1] != null) '${d.$2.split(' ').first} ${_n(l[d.$1])}'].join(' · '),
                  style: TextStyle(color: labDefs.any((d) => outOfRange(d.$1, l[d.$1])) ? C.red : C.ink3),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editForm(title: 'ABG / labs', defs: labDefs, row: l, list: 'labs', timed: true),
              ),
          ]),
        ),
    ]);
  }

  // ---------- fluids ----------

  static const fluidDefs = <(String, String)>[
    ('in_iv', 'In: IV mL'), ('in_oral', 'In: oral / NG mL'), ('in_blood', 'In: blood mL'),
    ('out_urine', 'Out: urine mL'), ('out_drain', 'Out: drains mL'), ('out_other', 'Out: other mL'),
  ];

  Widget _fluids(Map<String, Object?> m, IcuSummary s) {
    final fs = [..._rows(m, 'fluids')]
      ..sort((a, b) => '${a['date']}${icuShifts.indexOf('${a['shift']}')}'.compareTo('${b['date']}${icuShifts.indexOf('${b['shift']}')}'));
    final unchecked = fs.where((e) => e['ok'] == false).length;
    double tot(Map<String, Object?> f, String p) =>
        fluidDefs.where((d) => d.$1.startsWith(p)).fold<double>(0, (a, d) => a + (toNum(f[d.$1]) ?? 0));
    final arrival = parseT(m['arrival']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _toolbar([
        OutlinedButton.icon(
          onPressed: () => _editForm(
              title: 'Shift totals',
              defs: fluidDefs,
              row: {'date': isoDate(arrival ?? DateTime.now()), 'shift': icuShifts.first},
              list: 'fluids',
              timed: false),
          icon: const Icon(Icons.add),
          label: const Text('Add shift totals'),
        ),
      ], unchecked: unchecked, onConfirmAll: () => _confirmAll('fluids')),
      const SizedBox(height: 12),
      if (fs.isEmpty)
        const Panel(
            child: Text('No fluid totals yet. Enter the intake and output totals for each shift (07–15, 15–22, 22–07).',
                style: TextStyle(fontSize: 15, color: C.ink3)))
      else ...[
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final f in fs)
              ListTile(
                tileColor: f['ok'] == false ? C.amberSoft : null,
                title: Text('${fmtDate(f['date'])} · ${f['shift'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('In ${_n(tot(f, 'in'))} · Out ${_n(tot(f, 'out'))} · Balance ${_n(tot(f, 'in') - tot(f, 'out'))} mL'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _editForm(title: 'Shift totals', defs: fluidDefs, row: f, list: 'fluids', timed: false),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < s.dailyBalance.length; i++)
          Text(
              'Day ${i + 1} (${fmtDate(s.dailyBalance[i].$1)}): ${_n(s.dailyBalance[i].$2)} mL · cumulative ${_n(s.cumulativeBalance(i + 1))} mL',
              style: const TextStyle(fontSize: 14, color: C.ink2, fontFeatures: tabular)),
      ],
    ]);
  }

  Future<void> _editForm(
      {required String title, required List<(String, String)> defs, required Map<String, Object?> row, required String list, required bool timed}) async {
    final res = await showModalBottomSheet<Map<String, Object?>?>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _FormSheet(title: title, defs: defs, row: row, timed: timed),
    );
    if (res == null || !mounted) return;
    _update((x) {
      final l = _rows(x, list)..removeWhere((y) => jsonEncode(y) == jsonEncode(row));
      if (res['_delete'] != true) l.add(res);
      x[list] = timed ? sortedByTime(l) : l;
    });
  }

  // ---------- drugs ----------

  Widget _drugs(Map<String, Object?> m) {
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Strength in the 50 mL syringe', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text('Doses are worked out as (mg × 1000 × mL/h) ÷ (50 × 60 × kg). Changing a strength here changes only this patient.',
            style: TextStyle(fontSize: 13, color: C.ink3)),
        const SizedBox(height: 14),
        for (final d in icuDrugs) ...[
          Row(children: [
            Expanded(child: Text(d.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
            if (d.double_ == null)
              Text('${_n(strengthOf(m, d.key))} ${d.strengthUnit}', style: const TextStyle(fontSize: 15, color: C.ink2))
            else
              Segmented(
                options: ['Single ${_n(d.single)}', 'Double ${_n(d.double_)}'],
                value: strengthOf(m, d.key) == d.double_ ? 'Double ${_n(d.double_)}' : 'Single ${_n(d.single)}',
                clearable: false,
                onChanged: (v) => _update((x) {
                  final st = ((x['strengths'] as Map?) ?? {}).cast<String, Object?>();
                  st[d.key] = (v ?? '').startsWith('Double') ? d.double_ : d.single;
                  x['strengths'] = st;
                }),
              ),
          ]),
          const SizedBox(height: 10),
        ],
      ]),
    );
  }
}

Future<String?> _askNumber(BuildContext context, String title, Object? current, {String? hint}) async {
  final c = TextEditingController(text: current == null ? '' : _n(current));
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        decoration: InputDecoration(helperText: hint),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Save')),
      ],
    ),
  );
}

Widget _numField(TextEditingController c, String label, {double width = 132, String? key, bool allowT = false, ValueChanged<String>? onChanged}) =>
    SizedBox(
      width: width,
      child: TextField(
        controller: c,
        keyboardType: allowT ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true, signed: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(allowT ? r'[0-9tT]' : r'[0-9.\-]'))],
        textCapitalization: TextCapitalization.characters,
        style: const TextStyle(fontSize: 17, fontFeatures: tabular),
        decoration: InputDecoration(
          labelText: label,
          errorText: key != null && outOfRange(key, c.text) ? 'unusual' : null,
          isDense: true,
        ),
        onChanged: onChanged,
      ),
    );

Widget _sheetFrame(BuildContext context, String title, List<Widget> body, List<Widget> actions) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            ...body,
            const SizedBox(height: 20),
            Row(children: actions),
          ]),
        ),
      ),
    );

class _TimeButton extends StatelessWidget {
  const _TimeButton({required this.t, required this.onPick});
  final DateTime? t;
  final ValueChanged<DateTime> onPick;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), alignment: Alignment.centerLeft),
        onPressed: () async {
          final v = await pickDateTime(context, t);
          if (v != null) onPick(v);
        },
        icon: const Icon(Icons.schedule),
        label: Text(t == null ? 'Set time' : _dayHm(t!), style: const TextStyle(fontSize: 16, fontFeatures: tabular)),
      );
}

// ---------- one hour ----------

class _ReadingSheet extends StatefulWidget {
  const _ReadingSheet({required this.reading, required this.icu, required this.kg, required this.isNew});
  final Map<String, Object?> reading, icu;
  final double? kg;
  final bool isNew;
  @override
  State<_ReadingSheet> createState() => _ReadingSheetState();
}

class _ReadingSheetState extends State<_ReadingSheet> {
  static const keys = [('hr', 'HR'), ('sbp', 'Systolic'), ('dbp', 'Diastolic'), ('spo2', 'SpO₂ %'), ('rbs', 'RBS mg/dL'), ('urine', 'Urine mL'), ('drain', 'Drain mL')];
  late DateTime? t = parseT(widget.reading['t']);
  late String? support = widget.reading['support']?.toString();
  late final ctrls = {
    for (final k in [...keys.map((e) => e.$1), 'e', 'v', 'm']) k: TextEditingController(text: _n(widget.reading[k])),
  };
  late final drugCtrls = {
    for (final d in icuDrugs) d.key: TextEditingController(text: _n((widget.reading['drugs'] as Map?)?[d.key])),
  };

  @override
  void dispose() {
    for (final c in [...ctrls.values, ...drugCtrls.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, Object?> _result() {
    final out = <String, Object?>{'t': fmtT(t!), 'ok': true};
    for (final e in ctrls.entries) {
      final txt = e.value.text.trim();
      if (txt.isEmpty) continue;
      out[e.key] = e.key == 'v' && txt.toUpperCase() == 'T' ? 'T' : _num(txt);
    }
    if (support != null) out['support'] = support;
    final drugs = <String, Object?>{};
    for (final e in drugCtrls.entries) {
      final v = _num(e.value.text);
      if (v != null) drugs[e.key] = v;
    }
    if (drugs.isNotEmpty) out['drugs'] = drugs;
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final r = _result();
    return _sheetFrame(context, widget.isNew ? 'Add hour' : 'Edit hour', [
      _TimeButton(t: t, onPick: (v) => setState(() => t = v)),
      const SizedBox(height: 16),
      Wrap(spacing: 12, runSpacing: 14, children: [
        for (final k in keys) _numField(ctrls[k.$1]!, k.$2, key: k.$1, onChanged: (_) => setState(() {})),
      ]),
      const SizedBox(height: 16),
      const Text('GCS', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2)),
      const SizedBox(height: 8),
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _numField(ctrls['e']!, 'Eye 1–4', width: 96, key: 'e', onChanged: (_) => setState(() {})),
        _numField(ctrls['v']!, 'Verbal 1–5 / T', width: 120, allowT: true, onChanged: (_) => setState(() {})),
        _numField(ctrls['m']!, 'Motor 1–6', width: 96, key: 'm', onChanged: (_) => setState(() {})),
        if (gcsOf(r) != null) Text('= ${gcsOf(r)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 16),
      const Text('Support', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2)),
      const SizedBox(height: 8),
      Segmented(options: icuSupports, value: support, expand: true, onChanged: (v) => setState(() => support = v)),
      const SizedBox(height: 18),
      const Text('Infusions (mL/h, as on the sheet)', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2)),
      const SizedBox(height: 8),
      for (final d in icuDrugs)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(child: Text('${d.name} (${_n(strengthOf(widget.icu, d.key))} ${d.strengthUnit}/50 mL)', style: const TextStyle(fontSize: 14))),
            _numField(drugCtrls[d.key]!, 'mL/h', width: 96, key: 'drug', onChanged: (_) => setState(() {})),
            SizedBox(
              width: 128,
              child: Text(
                () {
                  final dose = doseOf(d.key, toNum(drugCtrls[d.key]!.text), strengthOf(widget.icu, d.key), widget.kg);
                  if (drugCtrls[d.key]!.text.trim().isEmpty) return '';
                  return dose == null ? 'needs weight' : '  ${dose.toStringAsFixed(d.iu ? 4 : 3)} ${d.unit}';
                }(),
                style: const TextStyle(fontSize: 12, color: C.autoInk),
              ),
            ),
          ]),
        ),
      if (visOf(widget.icu, r, widget.kg) case final v? when v > 0)
        Text('VIS ${_n(v)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: C.autoInk)),
    ], [
      if (!widget.isNew)
        TextButton(
          style: TextButton.styleFrom(foregroundColor: C.red),
          onPressed: () => Navigator.pop(context, {'_delete': true}),
          child: const Text('Delete hour'),
        ),
      const Spacer(),
      FilledButton(
        onPressed: t == null ? null : () => Navigator.pop(context, _result()),
        child: Text(widget.reading['ok'] == false ? 'Save & confirm' : 'Save'),
      ),
    ]);
  }
}

// ---------- event ----------

class _EventSheet extends StatefulWidget {
  const _EventSheet({required this.event});
  final Map<String, Object?>? event;
  @override
  State<_EventSheet> createState() => _EventSheetState();
}

class _EventSheetState extends State<_EventSheet> {
  late DateTime? t = parseT(widget.event?['t']) ?? DateTime.now();
  late String? type = widget.event?['type']?.toString();
  late String product = widget.event?['product']?.toString() ?? 'PRBC';
  late final units = TextEditingController(text: _n(widget.event?['units'] ?? 1));
  late final note = TextEditingController(text: widget.event?['note']?.toString() ?? '');

  @override
  void dispose() {
    units.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _sheetFrame(context, widget.event == null ? 'Add event' : 'Edit event', [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in icuEventTypes.entries) Pill(label: e.value, selected: type == e.key, onTap: () => setState(() => type = e.key)),
        ]),
        const SizedBox(height: 16),
        _TimeButton(t: t, onPick: (v) => setState(() => t = v)),
        if (type == 'blood') ...[
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in bloodProducts) Pill(label: p, selected: product == p, onTap: () => setState(() => product = p)),
          ]),
          const SizedBox(height: 12),
          _numField(units, 'Units'),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: note,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: type == 'reintubated' ? 'Reason' : 'Note (optional)'),
        ),
      ], [
        if (widget.event != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: C.red),
            onPressed: () => Navigator.pop(context, {'_delete': true}),
            child: const Text('Delete'),
          ),
        const Spacer(),
        FilledButton(
          onPressed: type == null || t == null
              ? null
              : () => Navigator.pop(context, {
                    't': fmtT(t!),
                    'type': type,
                    if (type == 'blood') 'product': product,
                    if (type == 'blood') 'units': _num(units.text) ?? 1,
                    if (note.text.trim().isNotEmpty) 'note': note.text.trim(),
                    'ok': true,
                  }),
          child: Text(widget.event?['ok'] == false ? 'Save & confirm' : 'Save'),
        ),
      ]);
}

// ---------- labs / fluid shift ----------

class _FormSheet extends StatefulWidget {
  const _FormSheet({required this.title, required this.defs, required this.row, required this.timed});
  final String title;
  final List<(String, String)> defs;
  final Map<String, Object?> row;
  final bool timed;
  @override
  State<_FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends State<_FormSheet> {
  late DateTime? t = parseT(widget.row['t']);
  late String date = widget.row['date']?.toString() ?? isoDate(DateTime.now());
  late String shift = widget.row['shift']?.toString() ?? icuShifts.first;
  late final ctrls = {for (final d in widget.defs) d.$1: TextEditingController(text: _n(widget.row[d.$1]))};
  bool get isNew => !widget.row.keys.any((k) => widget.defs.any((d) => d.$1 == k));

  @override
  void dispose() {
    for (final c in ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _sheetFrame(context, widget.title, [
        if (widget.timed)
          _TimeButton(t: t, onPick: (v) => setState(() => t = v))
        else ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), alignment: Alignment.centerLeft),
            onPressed: () async {
              final d = await showDatePicker(
                  context: context,
                  initialDate: DateTime.tryParse(date) ?? DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now().add(const Duration(days: 30)));
              if (d != null) setState(() => date = isoDate(d));
            },
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(fmtDate(date), style: const TextStyle(fontSize: 16)),
          ),
          const SizedBox(height: 12),
          Segmented(options: icuShifts, value: shift, expand: true, clearable: false, onChanged: (v) => setState(() => shift = v ?? shift)),
        ],
        const SizedBox(height: 16),
        Wrap(spacing: 12, runSpacing: 14, children: [
          for (final d in widget.defs) _numField(ctrls[d.$1]!, d.$2, width: 150, key: d.$1, onChanged: (_) => setState(() {})),
        ]),
      ], [
        if (!isNew)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: C.red),
            onPressed: () => Navigator.pop(context, {'_delete': true}),
            child: const Text('Delete'),
          ),
        const Spacer(),
        FilledButton(
          onPressed: widget.timed && t == null
              ? null
              : () => Navigator.pop(context, {
                    if (widget.timed) 't': fmtT(t!) else ...{'date': date, 'shift': shift},
                    for (final e in ctrls.entries)
                      if (_num(e.value.text) != null) e.key: _num(e.value.text),
                    'ok': true,
                  }),
          child: Text(widget.row['ok'] == false ? 'Save & confirm' : 'Save'),
        ),
      ]);
}

/// Settings › ICU drugs: the unit's standard strengths. New ICU records copy these; old records keep theirs.
class IcuDrugSettings extends StatefulWidget {
  const IcuDrugSettings({super.key});
  @override
  State<IcuDrugSettings> createState() => _IcuDrugSettingsState();
}

class _IcuDrugSettingsState extends State<IcuDrugSettings> {
  Map<String, double>? s;

  @override
  void initState() {
    super.initState();
    unitStrengths().then((v) {
      if (mounted) setState(() => s = v);
    });
  }

  Future<void> _set(String k, double v) async {
    final next = {...?s, k: v};
    await Prefs.set('icu_strengths', jsonEncode(next));
    if (mounted) setState(() => s = next);
  }

  @override
  Widget build(BuildContext context) {
    final cur = s;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('ICU drugs', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      const Text('Standard strength in a 50 mL syringe. New ICU records start with these; records already started keep their own.',
          style: TextStyle(fontSize: 14, color: C.ink3)),
      const SizedBox(height: 16),
      if (cur == null)
        const Center(child: CircularProgressIndicator())
      else
        Panel(
          child: Column(children: [
            for (final d in icuDrugs) ...[
              Row(children: [
                Expanded(child: Text(d.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                if (d.double_ == null)
                  Text('${_n(d.single)} ${d.strengthUnit}', style: const TextStyle(fontSize: 15, color: C.ink2))
                else
                  Segmented(
                    options: ['Single ${_n(d.single)}', 'Double ${_n(d.double_)}'],
                    value: cur[d.key] == d.double_ ? 'Double ${_n(d.double_)}' : 'Single ${_n(d.single)}',
                    clearable: false,
                    onChanged: (v) => _set(d.key, (v ?? '').startsWith('Double') ? d.double_! : d.single),
                  ),
              ]),
              const SizedBox(height: 10),
            ],
          ]),
        ),
    ]);
  }
}

// ---------- chart: one timeline ----------

class IcuChart extends StatelessWidget {
  const IcuChart({super.key, required this.data});
  final Map<String, Object?> data;

  static const red = Color(0xFFD92D20), blue = C.blue, green = C.green, amber = Color(0xFFF79009), purple = Color(0xFF7A5AF8);

  @override
  Widget build(BuildContext context) {
    final icu = icuOf(data)!;
    final rs = sortedByTime([for (final e in (icu['readings'] as List?) ?? const []) (e as Map).cast<String, Object?>()]);
    if (rs.isEmpty) {
      return const Panel(child: Text('Add hourly readings to see the chart.', style: TextStyle(fontSize: 15, color: C.ink3)));
    }
    final start = parseT(icu['arrival']) ?? parseT(rs.first['t'])!;
    final lastT = parseT(rs.last['t'])!;
    final endT = [lastT, parseT(icu['discharge']) ?? lastT].reduce((a, b) => a.isAfter(b) ? a : b);
    final hours = (endT.difference(start).inMinutes / 60).clamp(6, 24 * 14).toDouble();
    const pxH = 28.0, left = 48.0;
    final width = left + hours * pxH + 24;
    Widget legend(Color c, String t, {bool dashed = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 16, height: dashed ? 2 : 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 6),
          Text(t, style: const TextStyle(fontSize: 12, color: C.ink2)),
        ]);
    return Panel(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 14, runSpacing: 6, children: [
          legend(red, 'HR'), legend(blue, 'MAP'), legend(green, 'SpO₂'), legend(const Color(0xFF53B1FD), 'Urine mL'),
          legend(amber, 'Drain mL'), legend(purple, 'VIS'), legend(C.ink3, '0.5 mL/kg/h', dashed: true),
        ]),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: CustomPaint(
            size: Size(width, 420),
            painter: _IcuPainter(icu: icu, readings: rs, start: start, hours: hours, pxH: pxH, left: left, kg: icuWeight(data)),
          ),
        ),
        const SizedBox(height: 6),
        const Text('Scroll sideways for later hours. Vertical lines are events.', style: TextStyle(fontSize: 12, color: C.ink3)),
      ]),
    );
  }
}

class _IcuPainter extends CustomPainter {
  _IcuPainter({required this.icu, required this.readings, required this.start, required this.hours, required this.pxH, required this.left, this.kg});
  final Map<String, Object?> icu;
  final List<Map<String, Object?>> readings;
  final DateTime start;
  final double hours, pxH, left;
  final double? kg;

  double x(DateTime t) => left + t.difference(start).inMinutes / 60 * pxH;

  void _text(Canvas c, String s, Offset at, {double size = 10, Color color = C.ink3, bool right = false, FontWeight w = FontWeight.w500}) {
    final tp = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontSize: size, color: color, fontWeight: w)), textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(c, right ? at - Offset(tp.width, tp.height / 2) : at);
  }

  void _dashed(Canvas c, Offset a, Offset b, Paint p) {
    final len = (b - a).distance;
    final dir = (b - a) / len;
    for (var d = 0.0; d < len; d += 8) {
      c.drawLine(a + dir * d, a + dir * (d + 4 < len ? d + 4 : len), p);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    const evTop = 0.0, vTop = 26.0, vH = 160.0, uTop = 206.0, uH = 100.0, sTop = 326.0, sH = 64.0, axisY = 396.0;
    final right = left + hours * pxH;
    final grid = Paint()
      ..color = C.divider
      ..strokeWidth = 1;
    final axis = Paint()
      ..color = C.border
      ..strokeWidth = 1;

    // Panels: frame + horizontal guides
    for (final (top, h, label) in [(vTop, vH, 'Vitals'), (uTop, uH, 'Urine / drain'), (sTop, sH, 'VIS')]) {
      canvas.drawRect(Rect.fromLTWH(left, top, right - left, h), axis..style = PaintingStyle.stroke);
      _text(canvas, label, Offset(left + 4, top + 2), size: 10, color: C.ink4, w: FontWeight.w600);
    }
    axis.style = PaintingStyle.fill;
    // Hour grid + labels
    for (var hr = 0; hr <= hours; hr += 2) {
      final xx = left + hr * pxH;
      canvas.drawLine(Offset(xx, vTop), Offset(xx, sTop + sH), grid);
      final t = start.add(Duration(hours: hr));
      _text(canvas, '+${hr}h', Offset(xx - 8, axisY), size: 10, color: C.ink2, w: FontWeight.w600);
      _text(canvas, '${t.hour.toString().padLeft(2, '0')}:00', Offset(xx - 12, axisY + 12), size: 9);
    }

    // Vitals (0–200)
    double vy(double v) => vTop + vH - (v.clamp(0, 200) / 200) * vH;
    for (final g in [50, 100, 150]) {
      canvas.drawLine(Offset(left, vy(g.toDouble())), Offset(right, vy(g.toDouble())), grid);
      _text(canvas, '$g', Offset(left - 6, vy(g.toDouble())), right: true);
    }
    void line(double? Function(Map<String, Object?>) f, Color color, {bool dots = false}) {
      final p = Paint()
        ..color = color
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke;
      final path = Path();
      var started = false;
      for (final r in readings) {
        final v = f(r);
        if (v == null) {
          started = false;
          continue;
        }
        final pt = Offset(x(parseT(r['t'])!), vy(v));
        if (!dots) {
          if (started) {
            path.lineTo(pt.dx, pt.dy);
          } else {
            path.moveTo(pt.dx, pt.dy);
          }
          started = true;
        }
        canvas.drawCircle(pt, dots ? 2.6 : 2.2, Paint()..color = color);
      }
      if (!dots) canvas.drawPath(path, p);
    }

    line((r) => toNum(r['hr']), IcuChart.red);
    line((r) => mapOf(r)?.toDouble(), IcuChart.blue);
    line((r) => toNum(r['spo2']), IcuChart.green, dots: true);

    // Urine / drain bars, with the 0.5 mL/kg/h line
    final uMaxData = readings.fold<double>(0, (a, r) => [a, toNum(r['urine']) ?? 0, toNum(r['drain']) ?? 0].reduce((p, q) => p > q ? p : q));
    final thr = kg == null ? null : 0.5 * kg!;
    final uMax = [uMaxData, (thr ?? 0) * 1.4, 100.0].reduce((a, b) => a > b ? a : b);
    double uy(double v) => uTop + uH - (v / uMax) * uH;
    for (final r in readings) {
      final xx = x(parseT(r['t'])!);
      final u = toNum(r['urine']), d = toNum(r['drain']);
      if (u != null) canvas.drawRect(Rect.fromLTRB(xx - 9, uy(u), xx - 1, uTop + uH), Paint()..color = const Color(0xFF53B1FD));
      if (d != null) canvas.drawRect(Rect.fromLTRB(xx + 1, uy(d), xx + 9, uTop + uH), Paint()..color = IcuChart.amber);
    }
    _text(canvas, uMax.round().toString(), Offset(left - 6, uTop + 6), right: true);
    if (thr != null) {
      _dashed(canvas, Offset(left, uy(thr)), Offset(right, uy(thr)), Paint()
        ..color = C.ink3
        ..strokeWidth = 1.2);
      _text(canvas, '${thr.round()}', Offset(left - 6, uy(thr)), right: true);
    }

    // VIS step area
    final vis = [for (final r in readings) (parseT(r['t'])!, visOf(icu, r, kg) ?? 0.0)];
    final sMax = [vis.fold<double>(0, (a, v) => a > v.$2 ? a : v.$2), 10.0].reduce((a, b) => a > b ? a : b);
    double sy(double v) => sTop + sH - (v / sMax) * sH;
    final area = Path()..moveTo(x(vis.first.$1), sTop + sH);
    for (var i = 0; i < vis.length; i++) {
      final x0 = x(vis[i].$1) - pxH, x1 = x(vis[i].$1);
      area
        ..lineTo(x0 < left ? left : x0, sy(vis[i].$2))
        ..lineTo(x1, sy(vis[i].$2));
    }
    area
      ..lineTo(x(vis.last.$1), sTop + sH)
      ..close();
    canvas.drawPath(area, Paint()..color = IcuChart.purple.withAlpha(90));
    _text(canvas, sMax.round().toString(), Offset(left - 6, sTop + 6), right: true);

    // Events: vertical lines across all panels
    const short = {'intubated': 'Intub', 'extubated': 'Extub', 'reintubated': 'Re-intub', 'blood': 'Blood', 'theatre': 'OT', 'arrhythmia': 'Arrhy', 'other': 'Event'};
    for (final e in sortedByTime([for (final e in (icu['events'] as List?) ?? const []) (e as Map).cast<String, Object?>()])) {
      final xx = x(parseT(e['t'])!);
      if (xx < left || xx > right + 1) continue;
      final color = e['type'] == 'blood' ? IcuChart.red : C.ink2;
      _dashed(canvas, Offset(xx, vTop), Offset(xx, sTop + sH), Paint()
        ..color = color
        ..strokeWidth = 1.4);
      _text(canvas, short[e['type']] ?? 'Event', Offset(xx - 12, evTop + 6), size: 10, color: color, w: FontWeight.w700);
    }
  }

  @override
  bool shouldRepaint(covariant _IcuPainter old) => true;
}
