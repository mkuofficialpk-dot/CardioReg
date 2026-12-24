// The sheets that change one part of the ICU stay: an hour, an event, lab results or a shift, a time, the drug strengths.
// Used by the record's ICU section and by the page reader, which puts the photo the values came from on top ([source]).
// Each returns the changed row, {'_delete': true}, or null when closed without saving.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../calc/scores.dart' show toNum;
import '../data/icu.dart';
import '../theme.dart';
import '../widgets/common.dart' show fmtDate, isoDate;
import '../widgets/kit.dart';

typedef IcuRow = Map<String, Object?>;

const icuLabDefs = <(String, String)>[
  ('ph', 'pH'), ('pco2', 'pCO₂ mmHg'), ('po2', 'pO₂ mmHg'), ('hco3', 'HCO₃ mmol/L'), ('be', 'BE'), ('lactate', 'Lactate mmol/L'),
  ('na', 'Na'), ('k', 'K'), ('hb', 'Hb g/dL'), ('creatinine', 'Creatinine mg/dL'), ('urea', 'Urea mg/dL'),
  ('tlc', 'TLC ×10⁹/L'), ('plt', 'Platelets ×10⁹/L'),
];

const icuFluidDefs = <(String, String)>[
  ('in_iv', 'In: IV mL'), ('in_oral', 'In: oral / NG mL'), ('in_blood', 'In: blood mL'),
  ('out_urine', 'Out: urine mL'), ('out_drain', 'Out: drains mL'), ('out_other', 'Out: other mL'),
];

/// "08:00".
String icuClock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// "10 Nov".
String icuDay(DateTime t) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${t.day} ${m[t.month - 1]}';
}

/// A worked-out number, short.
String icuNumber(Object? v) {
  final n = toNum(v);
  if (n == null) return v?.toString() ?? '';
  return n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(n.abs() < 1 ? 3 : 1);
}

/// A stored value exactly as it is, never rounded (a pH of 7.31 is not 7.3).
String icuExact(Object? v) {
  final n = toNum(v);
  return n != null && n == n.roundToDouble() ? n.toInt().toString() : (v?.toString() ?? '');
}

Object? _typed(String s) {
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

Future<IcuRow?> editIcuHour(BuildContext context,
        {required IcuRow reading, required IcuRow icu, required double? kg, bool isNew = false, Widget? source}) =>
    kitSheet<IcuRow>(context,
        plain: false, builder: (_) => _HourSheet(reading: reading, icu: icu, kg: kg, isNew: isNew, source: source));

Future<IcuRow?> editIcuEvent(BuildContext context, IcuRow? event, {Widget? source}) =>
    kitSheet<IcuRow>(context, plain: false, builder: (_) => _EventSheet(event: event, source: source));

/// Lab results at a time ([timed]) or the totals of a shift.
Future<IcuRow?> editIcuValues(BuildContext context,
        {required String title, required List<(String, String)> defs, required IcuRow row, required bool timed, Widget? source}) =>
    kitSheet<IcuRow>(context,
        plain: false, builder: (_) => _ValuesSheet(title: title, defs: defs, row: row, timed: timed, source: source));

/// One moment, such as the arrival in the ICU.
Future<DateTime?> editIcuTime(BuildContext context, {required String title, required DateTime? time, String? note, Widget? source}) =>
    kitSheet<DateTime>(context, plain: false, builder: (_) => _MomentSheet(title: title, time: time, note: note, source: source));

/// How strong the infusions of this stay are. Every change is saved at once through [onChanged].
Future<void> editIcuStrengths(BuildContext context, IcuRow icu, void Function(String drug, double strength) onChanged) {
  final now = {for (final d in icuDrugs) d.key: strengthOf(icu, d.key) ?? d.single};
  return kitSheet<void>(
    context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const KitSheetTitle('Strength in the 50 mL syringe'),
        const Text('Doses and the VIS are worked out from these. A change here is for this patient only.',
            style: TextStyle(fontSize: 14.5, color: C.ink3, height: 1.45)),
        for (final d in icuDrugs) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 16, 2, 8),
            child: Row(children: [
              Expanded(child: Text(d.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600))),
              if (d.double_ == null)
                Text('${icuNumber(now[d.key])} ${d.strengthUnit}', style: const TextStyle(fontSize: 15.5, color: C.ink2)),
            ]),
          ),
          if (d.double_ case final strong?)
            KitSegments<double>(
              label: d.name,
              choices: {d.single: 'Single, ${icuNumber(d.single)} ${d.strengthUnit}', strong: 'Double, ${icuNumber(strong)} ${d.strengthUnit}'},
              value: now[d.key]!,
              onChanged: (v) {
                set(() => now[d.key] = v);
                onChanged(d.key, v);
              },
            ),
        ],
      ]),
    ),
  );
}

// ---------- parts ----------

class _Save extends StatelessWidget {
  const _Save(this.text, {required this.onPressed});
  final String text;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => FilledButton(onPressed: onPressed, child: Text(text, textAlign: TextAlign.center));
}

/// At the end of a sheet, away from Save.
class _Delete extends StatelessWidget {
  const _Delete(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: TextButton(
          style: TextButton.styleFrom(foregroundColor: C.red),
          onPressed: () => Navigator.pop(context, <String, Object?>{'_delete': true}),
          child: Text(text),
        ),
      );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 20, 0, 8),
        child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink3)),
      );
}

class _TimeButton extends StatelessWidget {
  const _TimeButton({required this.time, required this.onPick});
  final DateTime? time;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 14)),
        onPressed: () async {
          final v = await pickDateTime(context, time);
          if (v != null) onPick(v);
        },
        icon: const Icon(Icons.schedule, size: 21, color: C.ink4),
        label: Text(time == null ? 'Set the time' : '${icuDay(time!)}, ${icuClock(time!)}', style: const TextStyle(fontFeatures: tabular)),
      );
}

/// A number box that says when a value is out of the usual range and, once changed, what the reader had.
Widget _number(TextEditingController c, String label, {String? range, Object? was, required VoidCallback changed, bool letterT = false}) {
  final odd = range != null && outOfRange(range, c.text);
  final before = icuExact(was);
  return KitField(
    label: label,
    controller: c,
    keyboard: letterT ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true, signed: true),
    formatters: [FilteringTextInputFormatter.allow(RegExp(letterT ? '[0-9tT]' : r'[0-9.\-]'))],
    capitals: letterT ? TextCapitalization.characters : TextCapitalization.none,
    problem: odd,
    under: odd ? 'Out of range' : (before.isNotEmpty && before != c.text.trim() ? 'was $before' : null),
    onChanged: (_) => changed(),
  );
}

// ---------- one hour ----------

class _HourSheet extends StatefulWidget {
  const _HourSheet({required this.reading, required this.icu, required this.kg, required this.isNew, this.source});
  final IcuRow reading, icu;
  final double? kg;
  final bool isNew;
  final Widget? source;
  @override
  State<_HourSheet> createState() => _HourSheetState();
}

class _HourSheetState extends State<_HourSheet> {
  static const _keys = [
    ('hr', 'HR'), ('sbp', 'Systolic'), ('dbp', 'Diastolic'), ('spo2', 'SpO₂ %'), ('rbs', 'RBS mg/dL'), ('urine', 'Urine mL'), ('drain', 'Drain mL'),
  ];
  late DateTime? _time = parseT(widget.reading['t']);
  late String? _support = widget.reading['support']?.toString();
  late final Map<Object?, Object?> _drugsBefore = (widget.reading['drugs'] as Map?) ?? const {};
  late final _boxes = {
    for (final k in [..._keys.map((e) => e.$1), 'e', 'v', 'm']) k: TextEditingController(text: icuExact(widget.reading[k])),
  };
  late final _drugs = {for (final d in icuDrugs) d.key: TextEditingController(text: icuExact(_drugsBefore[d.key]))};

  @override
  void dispose() {
    for (final c in [..._boxes.values, ..._drugs.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() => setState(() {});

  IcuRow _result() {
    final out = <String, Object?>{'t': fmtT(_time!), 'ok': true};
    for (final e in _boxes.entries) {
      final text = e.value.text.trim();
      if (text.isEmpty) continue;
      out[e.key] = e.key == 'v' && text.toUpperCase() == 'T' ? 'T' : _typed(text);
    }
    if (_support != null) out['support'] = _support;
    final drugs = <String, Object?>{
      for (final e in _drugs.entries)
        if (_typed(e.value.text) case final v?) e.key: v,
    };
    if (drugs.isNotEmpty) out['drugs'] = drugs;
    return out;
  }

  Object? _was(Object? v) => widget.isNew ? null : v;

  @override
  Widget build(BuildContext context) {
    final time = _time;
    final row = _result();
    final arrival = parseT(widget.icu['arrival']);
    final after = arrival == null || time == null ? null : time.difference(arrival).inMinutes / 60;
    final toCheck = widget.reading['ok'] == false;
    return KitSheetBody(
      footer: _Save(toCheck ? 'Save and confirm ${icuClock(time!)}' : 'Save',
          onPressed: time == null ? null : () => Navigator.pop(context, _result())),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KitSheetTitle(widget.isNew ? 'Add an hour' : '${icuClock(time!)}, ${icuDay(time)}',
            more: after == null || after < 0 ? null : '+${icuNumber(after)} h after arrival'),
        if (widget.source != null) ...[widget.source!, const SizedBox(height: 16)],
        KitFieldGrid(children: [
          for (final (k, label) in _keys) _number(_boxes[k]!, label, range: k, was: _was(widget.reading[k]), changed: _changed),
        ]),
        const _Label('GCS'),
        Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
          Expanded(child: _number(_boxes['e']!, 'Eye', range: 'e', was: _was(widget.reading['e']), changed: _changed)),
          Expanded(child: _number(_boxes['v']!, 'Verbal or T', was: _was(widget.reading['v']), changed: _changed, letterT: true)),
          Expanded(child: _number(_boxes['m']!, 'Motor', range: 'm', was: _was(widget.reading['m']), changed: _changed)),
          Padding(
            padding: const EdgeInsets.only(top: 36),
            child: SizedBox(
                width: 48, child: Text(gcsOf(row) == null ? '' : '= ${gcsOf(row)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
          ),
        ]),
        const _Label('Support'),
        KitSegments<String?>(
          label: 'Support',
          choices: {for (final s in icuSupports) s: s},
          value: _support,
          onChanged: (v) => setState(() => _support = v == _support ? null : v),
        ),
        const _Label('Infusions, mL/h as on the sheet'),
        for (final d in icuDrugs) _drug(d),
        if (visOf(widget.icu, row, widget.kg) case final v? when v > 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('VIS ${icuNumber(v)}', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
          ),
        const _Label('Time of this hour'),
        _TimeButton(time: time, onPick: (v) => setState(() => _time = v)),
        if (!widget.isNew) const _Delete('Delete this hour'),
      ]),
    );
  }

  Widget _drug(IcuDrug d) {
    final box = _drugs[d.key]!;
    final strength = strengthOf(widget.icu, d.key);
    final dose = doseOf(d.key, toNum(box.text), strength, widget.kg);
    final before = icuExact(_was(_drugsBefore[d.key]));
    final odd = outOfRange('drug', box.text);
    final under = box.text.trim().isEmpty
        ? ''
        : odd
            ? 'Out of range'
            : dose == null
                ? 'needs the weight'
                : '${dose.toStringAsFixed(d.iu ? 4 : 3)} ${d.unit}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.divider))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.name, style: const TextStyle(fontSize: 15, color: C.ink)),
            Text('${icuNumber(strength)} ${d.strengthUnit} in 50 mL${before.isNotEmpty && before != box.text.trim() ? ' · was $before' : ''}',
                style: const TextStyle(fontSize: 12.5, color: C.ink4)),
          ]),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 76,
          child: Semantics(
            label: '${d.name}, mL per hour',
            child: TextField(
              controller: box,
              textAlign: TextAlign.center,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.]'))],
              style: const TextStyle(fontSize: 16, fontFeatures: tabular),
              decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 13)),
              onChanged: (_) => _changed(),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(width: 108, child: Text(under, style: TextStyle(fontSize: 12.5, color: odd ? C.red : C.ink3))),
      ]),
    );
  }
}

// ---------- event ----------

class _EventSheet extends StatefulWidget {
  const _EventSheet({required this.event, this.source});
  final IcuRow? event;
  final Widget? source;
  @override
  State<_EventSheet> createState() => _EventSheetState();
}

class _EventSheetState extends State<_EventSheet> {
  late DateTime? _time = parseT(widget.event?['t']) ?? DateTime.now();
  late String? _type = widget.event?['type']?.toString();
  late String _product = widget.event?['product']?.toString() ?? 'PRBC';
  late final _units = TextEditingController(text: icuExact(widget.event?['units'] ?? 1));
  late final _note = TextEditingController(text: widget.event?['note']?.toString() ?? '');

  @override
  void dispose() {
    _units.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KitSheetBody(
        footer: _Save(
          widget.event?['ok'] == false ? 'Save and confirm' : 'Save',
          onPressed: _type == null || _time == null
              ? null
              : () => Navigator.pop(context, <String, Object?>{
                    't': fmtT(_time!),
                    'type': _type,
                    if (_type == 'blood') 'product': _product,
                    if (_type == 'blood') 'units': _typed(_units.text) ?? 1,
                    if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
                    'ok': true,
                  }),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          KitSheetTitle(widget.event == null ? 'Add an event' : (icuEventTypes[widget.event!['type']] ?? 'Event')),
          if (widget.source != null) ...[widget.source!, const SizedBox(height: 16)],
          KitChoices(choices: icuEventTypes, value: _type, onChanged: (v) => setState(() => _type = v)),
          const SizedBox(height: 16),
          _TimeButton(time: _time, onPick: (v) => setState(() => _time = v)),
          if (_type == 'blood') ...[
            const _Label('Product'),
            KitChoices(choices: {for (final p in bloodProducts) p: p}, value: _product, onChanged: (v) => setState(() => _product = v)),
            const SizedBox(height: 16),
            KitFieldGrid(children: [_number(_units, 'Units', changed: () => setState(() {}))]),
          ],
          const SizedBox(height: 16),
          KitField(label: _type == 'reintubated' ? 'Reason' : 'Note (optional)', controller: _note, capitals: TextCapitalization.sentences),
          if (widget.event != null) const _Delete('Delete this event'),
        ]),
      );
}

// ---------- labs / fluid shift ----------

class _ValuesSheet extends StatefulWidget {
  const _ValuesSheet({required this.title, required this.defs, required this.row, required this.timed, this.source});
  final String title;
  final List<(String, String)> defs;
  final IcuRow row;
  final bool timed;
  final Widget? source;
  @override
  State<_ValuesSheet> createState() => _ValuesSheetState();
}

class _ValuesSheetState extends State<_ValuesSheet> {
  late DateTime? _time = parseT(widget.row['t']);
  late String _date = widget.row['date']?.toString() ?? isoDate(DateTime.now());
  late String _shift = widget.row['shift']?.toString() ?? icuShifts.first;
  late final _boxes = {for (final d in widget.defs) d.$1: TextEditingController(text: icuExact(widget.row[d.$1]))};
  bool get _isNew => !widget.row.keys.any((k) => widget.defs.any((d) => d.$1 == k));

  @override
  void dispose() {
    for (final c in _boxes.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KitSheetBody(
        footer: _Save(
          widget.row['ok'] == false ? 'Save and confirm' : 'Save',
          onPressed: widget.timed && _time == null
              ? null
              : () => Navigator.pop(context, <String, Object?>{
                    if (widget.timed) 't': fmtT(_time!) else ...{'date': _date, 'shift': _shift},
                    for (final e in _boxes.entries)
                      if (_typed(e.value.text) case final v?) e.key: v,
                    'ok': true,
                  }),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          KitSheetTitle(widget.title),
          if (widget.source != null) ...[widget.source!, const SizedBox(height: 16)],
          if (widget.timed)
            _TimeButton(time: _time, onPick: (v) => setState(() => _time = v))
          else ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 14)),
              onPressed: () async {
                final d = await showDatePicker(
                    context: context,
                    initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now().add(const Duration(days: 30)));
                if (d != null) setState(() => _date = isoDate(d));
              },
              icon: const Icon(Icons.calendar_today_outlined, size: 21, color: C.ink4),
              label: Text(fmtDate(_date)),
            ),
            const SizedBox(height: 10),
            KitSegments<String>(
                label: 'Shift', choices: {for (final s in icuShifts) s: s}, value: _shift, onChanged: (v) => setState(() => _shift = v)),
          ],
          const SizedBox(height: 16),
          KitFieldGrid(minWidth: 132, children: [
            for (final (k, label) in widget.defs)
              _number(_boxes[k]!, label, range: k, was: _isNew ? null : widget.row[k], changed: () => setState(() {})),
          ]),
          if (!_isNew) const _Delete('Delete these values'),
        ]),
      );
}

// ---------- one moment ----------

class _MomentSheet extends StatefulWidget {
  const _MomentSheet({required this.title, required this.time, this.note, this.source});
  final String title;
  final DateTime? time;
  final String? note;
  final Widget? source;
  @override
  State<_MomentSheet> createState() => _MomentSheetState();
}

class _MomentSheetState extends State<_MomentSheet> {
  late DateTime? _time = widget.time;

  @override
  Widget build(BuildContext context) => KitSheetBody(
        footer: _Save('Save and confirm', onPressed: _time == null ? null : () => Navigator.pop(context, _time)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          KitSheetTitle(widget.title),
          if (widget.source != null) ...[widget.source!, const SizedBox(height: 16)],
          if (widget.note != null) ...[
            Text(widget.note!, style: const TextStyle(fontSize: 14.5, color: C.ink3, height: 1.45)),
            const SizedBox(height: 14),
          ],
          _TimeButton(time: _time, onPick: (v) => setState(() => _time = v)),
        ]),
      );
}
