// The ICU flow sheet after reading: hours, events, labs and fluids, each with what needs a look first and then
// everything, laid out like the paper. Design v4 screens 34-35. The rules are in icu_check.dart.

import 'package:flutter/material.dart';

import '../../calc/scores.dart' show toNum;
import '../../data/icu.dart';
import '../../features/icu/icu_sheets.dart';
import '../../theme.dart';
import '../model/capture_section.dart';
import '../model/section_read.dart';
import '../reading/read_result.dart';
import '../session/capture_controller.dart';
import 'flow_table.dart';
import 'icu_check.dart';
import 'kit/capture_theme.dart';
import 'read_flow.dart';
import 'section_screen.dart';
import 'value_rows.dart';
import 'value_sheet.dart';
import 'widgets.dart';

class IcuValuesScreen extends StatefulWidget {
  const IcuValuesScreen({super.key, required this.controller, this.section = CaptureSection.icu});
  final CaptureController controller;
  final CaptureSection section;

  @override
  State<IcuValuesScreen> createState() => _IcuValuesScreenState();
}

class _IcuValuesScreenState extends State<IcuValuesScreen> {
  CaptureController get c => widget.controller;
  CaptureSection get section => widget.section;

  IcuTab _tab = IcuTab.hourly;
  final _hours = ScrollController();

  @override
  void dispose() {
    _hours.dispose();
    super.dispose();
  }

  IcuCheck? get _check {
    final stay = c.icuOf(section);
    return stay == null ? null : IcuCheck(stay, c.resultOf(section)?.icuRows ?? const []);
  }

  Future<void> _save(IcuRow stay) => c.setIcu(section, stay);

  // ------------------------------------------------------------------ opening a row

  /// The photo a row came from, for the top of its sheet.
  Widget? _source(IcuCheck check, IcuTab tab, IcuRow row) {
    final read = check.sourceOf(tab, row);
    if (read == null || read.page == null) return null;
    final ids = c.readOf(section)?.readPageIds ?? const [];
    final page = read.page!;
    final red = check.looksOf(tab, row);
    return SourceNote(
      controller: c,
      pageId: page >= 1 && page <= ids.length ? ids[page - 1] : null,
      box: read.box,
      text: 'Photo $page.',
      problem: red.isEmpty ? null : sentence({for (final l in red) ...l.why}),
    );
  }

  Future<void> _open(IcuTab tab, IcuRow? row) async {
    final check = _check;
    if (check == null) return;
    final source = row == null ? null : _source(check, tab, row);
    final arrival = check.arrival;
    final edited = await switch (tab) {
      IcuTab.hourly => editIcuHour(context, reading: row ?? _nextHour(check), icu: check.stay, kg: check.kg, isNew: row == null, source: source),
      IcuTab.events => editIcuEvent(context, row, source: source),
      IcuTab.labs => editIcuValues(context,
          title: row == null ? 'Add lab results' : 'Lab results, ${check.when(tab, row)}, ${check.day(tab, row)}',
          defs: icuLabDefs,
          row: row ?? {'t': fmtT(arrival ?? DateTime.now())},
          timed: true,
          source: source),
      IcuTab.fluids => editIcuValues(context,
          title: row == null ? 'Add a shift' : 'Shift ${check.when(tab, row)}, ${check.day(tab, row)}',
          defs: icuFluidDefs,
          row: row ?? {'date': fmtT(arrival ?? DateTime.now()).substring(0, 10), 'shift': icuShifts.first},
          timed: false,
          source: source),
    };
    // The stay may have changed while the sheet was open.
    final now = _check;
    if (edited != null && now != null && mounted) await _save(now.withRow(tab, row, edited));
  }

  static IcuRow _nextHour(IcuCheck check) {
    final hours = check.rows(IcuTab.hourly);
    final last = hours.isEmpty ? check.arrival : parseT(hours.last['t']);
    return {
      't': fmtT(last?.add(const Duration(hours: 1)) ?? DateTime.now()),
      if (hours.isNotEmpty) 'support': hours.last['support'],
    };
  }

  Future<void> _openTime(String key, String title, String note) async {
    final stay = _check?.stay;
    if (stay == null) return;
    final t = await editIcuTime(context, title: title, time: parseT(stay[key]), note: note);
    final now = _check?.stay;
    if (t == null || now == null) return;
    await _save({...now, key: fmtT(t)}..removeWhere((k, _) => key == 'arrival' && k == 'arrival_ok'));
  }

  Future<void> _openWeight() async {
    final box = TextEditingController(text: icuExact(_check?.stay['weight']));
    final text = await kitSheet<String>(
      context,
      plain: false,
      builder: (d) => KitSheetBody(
        footer: FilledButton(onPressed: () => Navigator.pop(d, box.text.trim()), child: const Text('Save')),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const KitSheetTitle('Weight in the ICU'),
          KitField(
              label: 'Weight, kg', controller: box, keyboard: const TextInputType.numberWithOptions(decimal: true)),
          const SizedBox(height: 12),
          const Text('Leave it empty to use the weight in the patient\'s record.',
              style: TextStyle(fontSize: 14, color: C.ink3, height: 1.45)),
        ]),
      ),
    );
    final now = _check?.stay;
    if (text == null || now == null) return;
    final kg = toNum(text);
    if (text.isNotEmpty && (kg == null || outOfRange('weight', kg))) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('Not saved. The weight must be between 2 and 300 kg.')));
      }
      return;
    }
    await _save({...now, 'weight': kg}..removeWhere((k, v) => k == 'weight' && v == null));
  }

  Future<void> _openStrengths() async {
    final stay = _check?.stay;
    if (stay == null) return;
    await editIcuStrengths(context, stay, (drug, strength) {
      final now = _check?.stay;
      if (now != null) _save({...now, 'strengths': {...?(now['strengths'] as Map?), drug: strength}});
    });
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final check = _check;
            final state = c.stateOf(section);
            final photos = c.readOf(section)?.readPageIds.length ?? 0;
            final hours = check?.rows(IcuTab.hourly).length ?? 0;
            return Scaffold(
              backgroundColor: C.bg,
              appBar: CaptureBar(
                title: section.title,
                sub: state == ReadState.reading
                    ? 'Reading new pages'
                    : 'Read from ${photos == 1 ? '1 photo' : '$photos photos'}, ${hours == 1 ? '1 hour' : '$hours hours'}',
                actions: [
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_vert),
                    onSelected: (_) => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => SectionScreen(controller: c, section: section, showPages: true))),
                    itemBuilder: (_) =>
                        [menuItem('pages', Icons.photo_library_outlined, 'Pages (${c.pagesIn(section).length}), add or retake')],
                  ),
                ],
              ),
              body: SafeArea(
                bottom: false,
                child: LayoutBuilder(builder: (context, box) {
                  final side = sideOf(box.maxWidth);
                  return ListView(
                    // Each tab starts at its top.
                    key: ValueKey(_tab),
                    padding: EdgeInsets.fromLTRB(side, 4, side, listEnd),
                    children: [
                      if (check != null)
                        KitSegments<IcuTab>(
                          label: 'Part of the ICU sheet',
                          choices: {for (final t in IcuTab.values) t: t.title},
                          value: _tab,
                          onChanged: (t) => setState(() => _tab = t),
                        ),
                      ..._notes(state),
                      if (check == null)
                        const Padding(
                          padding: EdgeInsets.only(top: 24),
                          child: Text('The reader found no ICU rows on these pages.',
                              textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: C.ink3)),
                        )
                      else ...[
                        ..._looks(check),
                        ...switch (_tab) {
                          IcuTab.hourly => _hourly(check, box.maxWidth - 2 * side),
                          IcuTab.events => _events(check),
                          IcuTab.labs => _labs(check),
                          IcuTab.fluids => _fluids(check),
                        },
                      ],
                    ],
                  );
                }),
              ),
              bottomNavigationBar: _bottom(check),
            );
          },
        ),
      );

  List<Widget> _notes(ReadState state) {
    final fresh = c.newPagesIn(section).length;
    return [
      if (fresh > 0 && state != ReadState.reading && state != ReadState.waiting)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: SoftButton(
              label: 'Read ${fresh == 1 ? '1 new page' : '$fresh new pages'}', onPressed: () => readWithCheck(context, c, [section])),
        ),
      for (final u in c.resultOf(section)?.unreadable ?? const <Unreadable>[])
        if (u.page case final photo? when u.key == null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: QuietNote(Icons.visibility_off_outlined, 'Could not read: ${u.what.toLowerCase()}, photo $photo'),
          ),
    ];
  }

  Widget _bottom(IcuCheck? check) {
    final bulk = check?.bulk(_tab) ?? 0;
    // When this part is done, the next one that still has something to check.
    final next = check == null ? null : IcuTab.values.where((t) => t != _tab && check.toCheck(t) > 0).firstOrNull;
    return BottomActions(hint: check != null && check.looks(_tab).isNotEmpty ? 'Red values need their own tap first' : null, children: [
      if (check != null && bulk > 0)
        FilledButton(onPressed: () => _save(check.confirmAll(_tab)), child: Text('I checked all $bulk — confirm', textAlign: TextAlign.center))
      else if (check != null && next != null)
        FilledButton(
            onPressed: () => setState(() => _tab = next), child: Text('Next: ${next.title}, ${check.toCheck(next)} to check', textAlign: TextAlign.center))
      else
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to Pages')),
    ]);
  }

  List<Widget> _looks(IcuCheck check) {
    final looks = check.looks(_tab);
    if (looks.isEmpty) return const [];
    return [
      ValueHeading('Look at these first (${looks.length})'),
      KitGroup(children: [
        for (final l in looks)
          ValueRow(
            title: l.title,
            sub: [l.where, ...l.why].where((s) => s.isNotEmpty).join(' · '),
            value: l.value.isEmpty ? null : l.value,
            status: ValueStatus(confirmed: false, red: l.word),
            onTap: () => _open(_tab, l.row),
          ),
      ]),
    ];
  }

  Widget _hint(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 12, 2, 0),
        child: Text(text, style: const TextStyle(fontSize: 13, color: C.ink4, height: 1.5)),
      );

  Widget _none(String text) => KitGroup(children: [
        Padding(
          padding: const EdgeInsets.all(18),
          child: Text(text, style: const TextStyle(fontSize: 14.5, color: C.ink3, height: 1.45)),
        ),
      ]);

  // ---------- hours

  List<Widget> _hourly(IcuCheck check, double width) {
    final stay = check.stay, kg = check.kg, arrival = check.arrival, left = parseT(stay['discharge']);
    final hours = check.rows(IcuTab.hourly);
    final drugs = icuDrugs.where((d) => hours.any((r) => (toNum((r['drugs'] as Map?)?[d.key]) ?? 0) > 0)).toList();
    String moment(DateTime t) => '${icuDay(t)}, ${icuClock(t)}';
    return [
      const ValueHeading('This stay'),
      KitGroup(children: [
        ValueRow(
          title: 'Arrival in ICU',
          sub: arrival == null ? 'Every hour is counted from it' : null,
          value: arrival == null ? 'Set the time' : moment(arrival),
          status: arrival == null ? null : ValueStatus(confirmed: !check.arrivalToCheck),
          onTap: () => _openTime('arrival', 'Arrival in ICU', 'Every hour of the sheet (+1 h, +6 h, +24 h) is counted from this time.'),
        ),
        ValueRow(
          title: 'Left ICU',
          value: left == null ? 'Not read' : moment(left),
          onTap: () => _openTime('discharge', 'Left ICU', 'The hours in the ICU are worked out from it.'),
        ),
        ValueRow(
          title: 'Weight',
          sub: stay['weight'] == null ? 'The weight in the patient\'s record is used' : 'For the doses and urine in mL/kg/h',
          value: stay['weight'] == null ? 'Not read' : '${icuExact(stay['weight'])} kg',
          onTap: _openWeight,
        ),
        ValueRow(
          title: 'Drug strengths',
          sub: [
            for (final d in drugs.isEmpty ? icuDrugs.take(2) : drugs)
              '${d.name}${d.double_ == null ? '' : strengthOf(stay, d.key) == d.double_ ? ' double' : ' single'}, '
                  '${icuNumber(strengthOf(stay, d.key))} ${d.strengthUnit} in 50 mL',
          ].join(' · '),
          action: SoftButton(small: true, label: 'Change', onPressed: _openStrengths),
        ),
      ]),
      const ValueHeading('All hours'),
      if (hours.isEmpty)
        _none('No hours were read.')
      else ...[
        _HourPicker(hours: [for (final r in hours) parseT(r['t'])!], arrival: arrival, scroll: _hours),
        const SizedBox(height: 12),
        _hourTable(check, hours, drugs, kg),
        _hint('Tap a column to check or fix that hour. Red needs a look; amber is read and still to check; blue is confirmed. '
            'Swipe the hours sideways; the row names stay.'),
      ],
      AddMissed('Add an hour the reader missed', onTap: () => _open(IcuTab.hourly, null)),
    ];
  }

  Widget _hourTable(IcuCheck check, List<IcuRow> hours, List<IcuDrug> drugs, double? kg) {
    double? urineRate(IcuRow r) {
      final u = toNum(r['urine']);
      return u == null || kg == null ? null : u / kg;
    }

    // Name, unit on its own line, what stands in the cell, and which values of the hour it shows.
    final rows = <(String, String?, String Function(IcuRow), Set<String>)>[
      ('HR', null, (r) => icuExact(r['hr']), {'hr'}),
      ('BP', null, (r) => r['sbp'] == null && r['dbp'] == null ? '' : '${icuExact(r['sbp'])}/${icuExact(r['dbp'])}', {'sbp', 'dbp'}),
      ('MAP', null, (r) => '${mapOf(r) ?? ''}', const {}),
      ('SpO₂', null, (r) => icuExact(r['spo2']), {'spo2'}),
      ('GCS', null, (r) => gcsOf(r) ?? '', {'e', 'v', 'm'}),
      ('Support', null, (r) => switch (r['support']) { 'Ventilator' => 'Vent', 'Oxygen' => 'O₂', 'Room air' => 'Air', _ => '' }, {'support'}),
      ('RBS', null, (r) => icuExact(r['rbs']), {'rbs'}),
      ('Urine', null, (r) => icuExact(r['urine']), {'urine'}),
      ('mL/kg/h', null, (r) => urineRate(r)?.toStringAsFixed(1) ?? '', const {}),
      ('Drain', null, (r) => icuExact(r['drain']), {'drain'}),
      for (final d in drugs) (d.name, 'mL/h', (r) => icuExact((r['drugs'] as Map?)?[d.key]), {'drug:${d.key}'}),
      if (drugs.isNotEmpty)
        ('VIS', null, (r) {
          final v = visOf(check.stay, r, kg);
          return v == null ? '' : icuNumber(v);
        }, const {}),
    ];
    return FlowTable(
      scroll: _hours,
      rows: [for (final r in rows) (r.$1, r.$2)],
      columns: [
        for (final r in hours)
          () {
            final t = parseT(r['t'])!;
            final red = {for (final l in check.looksOf(IcuTab.hourly, r)) l.cell};
            return FlowColumn(
              title: icuClock(t),
              sub: check.arrival == null ? icuDay(t) : _after(t.difference(check.arrival!)),
              checked: r['ok'] != false,
              cells: [for (final d in rows) d.$3(r)],
              red: {
                for (final (i, d) in rows.indexed)
                  if (red.any(d.$4.contains) ||
                      d.$4.any((k) => IcuCheck.isOutside(r, k)) ||
                      (d.$1 == 'mL/kg/h' && (urineRate(r) ?? 1) < .5))
                    i,
              },
              onTap: () => _open(IcuTab.hourly, r),
            );
          }(),
      ],
    );
  }

  static String _after(Duration d) {
    final h = d.inMinutes / 60;
    return '${h < 0 ? '−' : '+'}${icuNumber(double.parse(h.abs().toStringAsFixed(1)))} h';
  }

  // ---------- events

  List<Widget> _events(IcuCheck check) {
    final events = check.rows(IcuTab.events);
    // Those that need a look are already above.
    final rest = [for (final e in events) if (check.looksOf(IcuTab.events, e).isEmpty) e];
    return [
      if (rest.isNotEmpty || events.isEmpty) ValueHeading(rest.length == events.length ? 'All events (${events.length})' : 'Other events (${rest.length})'),
      if (events.isEmpty) _none('No events were read.'),
      if (rest.isNotEmpty)
        KitGroup(children: [
          for (final e in rest)
            ValueRow(
              title: IcuCheck.eventName(e),
              sub: [
                check.day(IcuTab.events, e),
                if (check.sourceOf(IcuTab.events, e)?.page case final p?) 'photo $p',
                if ('${e['note'] ?? ''}'.isNotEmpty) '“${e['note']}”',
              ].join(' · '),
              value: IcuCheck.eventValue(e),
              status: ValueStatus(confirmed: e['ok'] != false),
              onTap: () => _open(IcuTab.events, e),
            ),
        ]),
      AddMissed('Add an event the reader missed', onTap: () => _open(IcuTab.events, null)),
      _hint('Ventilation hours are worked out from intubated and extubated, so their times matter.'),
    ];
  }

  // ---------- labs

  List<Widget> _labs(IcuCheck check) {
    final labs = check.rows(IcuTab.labs);
    final defs = [for (final d in icuLabDefs) if (labs.any((r) => r[d.$1] != null)) d];
    final peak = summarise({'_icu': check.stay}).peakLactate;
    return [
      const ValueHeading('All results'),
      if (labs.isEmpty)
        _none('No lab results were read.')
      else
        FlowTable(
          rows: [for (final d in defs) (d.$2.split(' ').first, null)],
          columns: [
            for (final r in labs)
              () {
                final red = {for (final l in check.looksOf(IcuTab.labs, r)) l.cell};
                return FlowColumn(
                  title: check.when(IcuTab.labs, r),
                  sub: check.day(IcuTab.labs, r),
                  checked: r['ok'] != false,
                  cells: [for (final d in defs) icuExact(r[d.$1]).replaceFirst('-', '−')],
                  red: {for (final (i, d) in defs.indexed) if (red.contains(d.$1) || outOfRange(d.$1, r[d.$1])) i},
                  onTap: () => _open(IcuTab.labs, r),
                );
              }(),
          ],
        ),
      if (peak != null) _hint('Tap a column to check or fix it. Peak lactate is worked out from these: ${icuNumber(peak)}.'),
      AddMissed('Add results the reader missed', onTap: () => _open(IcuTab.labs, null)),
    ];
  }

  // ---------- fluids

  List<Widget> _fluids(IcuCheck check) {
    final shifts = check.rows(IcuTab.fluids);
    final names = IcuCheck.names(IcuTab.fluids);
    double total(IcuRow r, String side) =>
        names.keys.where((k) => k.startsWith(side)).fold(0, (sum, k) => sum + (toNum(r[k]) ?? 0));
    return [
      const ValueHeading('Shifts, mL'),
      if (shifts.isEmpty)
        _none('No shift totals were read.')
      else
        FlowTable(
          rows: [for (final n in names.values) (n, null), ('Balance', null)],
          columns: [
            for (final r in shifts)
              () {
                final red = {for (final l in check.looksOf(IcuTab.fluids, r)) l.cell};
                final balance = total(r, 'in_') - total(r, 'out_');
                return FlowColumn(
                  title: check.when(IcuTab.fluids, r),
                  sub: check.day(IcuTab.fluids, r),
                  checked: r['ok'] != false,
                  cells: [
                    for (final k in names.keys) icuExact(r[k]),
                    '${balance > 0 ? '+' : balance < 0 ? '−' : ''}${icuNumber(balance.abs())}',
                  ],
                  red: {for (final (i, k) in names.keys.indexed) if (red.contains(k)) i},
                  onTap: () => _open(IcuTab.fluids, r),
                );
              }(),
          ],
        ),
      if (shifts.isNotEmpty) _hint('Balance is worked out (in minus out) and fills the fluid balance of days 1 to 3.'),
      AddMissed('Add a shift the reader missed', onTap: () => _open(IcuTab.fluids, null)),
    ];
  }
}

/// Day buttons and a clock, to jump to an hour of a long stay.
class _HourPicker extends StatelessWidget {
  const _HourPicker({required this.hours, required this.arrival, required this.scroll});
  final List<DateTime> hours;
  final DateTime? arrival;
  final ScrollController scroll;

  static DateTime _date(DateTime t) => DateTime(t.year, t.month, t.day);

  void _go(BuildContext context, int index) {
    if (!scroll.hasClients) return;
    final to = (index * FlowTable.columnWidth(context)).clamp(0.0, scroll.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(to);
    } else {
      scroll.animateTo(to, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final days = {for (final h in hours) _date(h)}.toList();
    final first = arrival == null ? days.first : _date(arrival!);
    return ListenableBuilder(
      listenable: scroll,
      builder: (context, _) {
        final offset = scroll.hasClients ? scroll.offset : 0.0;
        final at = (offset / FlowTable.columnWidth(context)).round().clamp(0, hours.length - 1);
        final shown = _date(hours[at]);
        return Row(children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(spacing: 8, children: [
                for (final d in days)
                  KitPill('Day ${DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(first.year, first.month, first.day)).inDays + 1} · ${icuDay(d)}',
                      on: d == shown, onTap: () => _go(context, hours.indexWhere((h) => _date(h) == d))),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Go to an hour',
            style: IconButton.styleFrom(backgroundColor: C.tonal, foregroundColor: C.tonalInk),
            icon: const Icon(Icons.schedule, size: 22),
            onPressed: () async {
              final t = await showTimePicker(
                context: context,
                helpText: 'Go to an hour of ${icuDay(shown)}',
                initialTime: TimeOfDay.fromDateTime(hours[at]),
                builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!),
              );
              if (t == null || !context.mounted) return;
              final want = shown.add(Duration(hours: t.hour, minutes: t.minute));
              var best = 0;
              for (var i = 1; i < hours.length; i++) {
                if (hours[i].difference(want).abs() < hours[best].difference(want).abs()) best = i;
              }
              _go(context, best);
            },
          ),
        ]);
      },
    );
  }
}
