import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../calc/scores.dart' show toNum;
import '../../fields.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show fmtDate, isoDate;
import '../../widgets/kit.dart';
import 'record_model.dart';
import 'section_layout.dart';

/// "62" is 62, "1.4" is 1.4, anything else stays as typed.
Object numOrText(String v) {
  final n = toNum(v);
  if (n == null) return v;
  return n == n.roundToDouble() && !v.contains('.') ? n.toInt() : n;
}

/// The boxes of one group on a white surface, two or three side by side where they fit.
class FieldGroupCard extends StatelessWidget {
  const FieldGroupCard({super.key, required this.model, required this.fields, this.fromIcu = const {}});
  final RecordModel model;
  final List<FieldDef> fields;

  /// Filled from the ICU record; still open for typing.
  final Set<String> fromIcu;

  static bool _short(FieldDef f, int columns) => switch (f.type) {
        'n' || 'c' => true,
        't' || 'd' => columns > 2,
        's' => (f.opts ?? const []).length <= 2 && (f.opts ?? const []).every((o) => o.length <= 6),
        _ => false,
      };

  @override
  Widget build(BuildContext context) => Material(
        color: C.surface,
        borderRadius: BorderRadius.circular(18),
        elevation: .6,
        shadowColor: const Color(0x33101828),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          child: LayoutBuilder(builder: (context, box) {
            const least = 138.0, gap = 12.0;
            final columns = ((box.maxWidth + gap) / (least * MediaQuery.textScalerOf(context).scale(16) / 16 + gap)).floor().clamp(1, 3);
            final rows = <List<FieldDef>>[];
            for (final f in fields) {
              final short = _short(f, columns);
              if (short && rows.isNotEmpty && rows.last.length < columns && _short(rows.last.first, columns)) {
                rows.last.add(f);
              } else {
                rows.add([f]);
              }
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
              for (final r in rows)
                if (_short(r.first, columns)) _line(r, columns, gap) else _single(r.first),
            ]);
          }),
        ),
      );

  Widget _name(FieldDef f) => KitFieldName(nameAndUnit(f).$1);

  Widget _single(FieldDef f) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_name(f), const SizedBox(height: 6), _box(f)]);

  /// Names stand on one line and boxes on one line, also when a name takes two lines.
  Widget _line(List<FieldDef> row, int columns, double gap) => Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.top,
        columnWidths: {for (var i = 1; i < columns * 2 - 1; i += 2) i: FixedColumnWidth(gap)},
        children: [
          for (final part in [_name, _box])
            TableRow(children: [
              for (var i = 0; i < columns; i++) ...[
                if (i > 0) const SizedBox.shrink(),
                i >= row.length
                    ? const SizedBox.shrink()
                    : part == _name
                        ? TableCell(
                            verticalAlignment: TableCellVerticalAlignment.bottom,
                            child: Padding(padding: const EdgeInsets.only(bottom: 6), child: part(row[i])))
                        : part(row[i]),
              ],
            ]),
        ],
      );

  Widget _box(FieldDef f) => RecordField(key: ValueKey(f.k), model: model, field: f, fromIcu: fromIcu.contains(f.k));
}

/// One value: the box for it, and under it what there is to say about it.
class RecordField extends StatelessWidget {
  const RecordField({super.key, required this.model, required this.field, this.fromIcu = false});
  final RecordModel model;
  final FieldDef field;
  final bool fromIcu;

  @override
  Widget build(BuildContext context) {
    final f = field, value = model.data[f.k];
    final toCheck = model.record.unverified.contains(f.k);
    final warning = filled(value) ? model.warning(f.k) : null;
    final (name, unit) = nameAndUnit(f);
    final Widget box = switch (f.type) {
      'c' => _WorkedOut(name: name, value: value, unit: unit),
      's' => Semantics(
          label: f.label,
          container: true,
          explicitChildNodes: true,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final o in f.opts ?? const <String>[])
              KitPill(o, on: '$value' == o, toCheck: toCheck, onTap: () => model.set(f.k, '$value' == o ? null : o)),
          ]),
        ),
      'd' => DateBox(name: f.label, value: value?.toString(), toCheck: toCheck, problem: warning != null, onChanged: (v) => model.set(f.k, v)),
      _ => _TextBox(model: model, field: f, name: name, unit: unit, toCheck: toCheck, problem: warning != null, quiet: fromIcu),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      box,
      if (warning != null) _under(warning, C.red),
      if (toCheck) ToCheckLine(onConfirm: () => model.confirm([f.k])),
      if (warning == null && !toCheck && f.help != null) _under(f.help!, C.ink4),
    ]);
  }

  static Widget _under(String text, Color color) => Padding(
        padding: const EdgeInsets.fromLTRB(3, 5, 0, 0),
        child: Text(text, style: TextStyle(fontSize: 12.5, height: 1.35, color: color)),
      );
}

/// "To check" and the way to say that it is right.
class ToCheckLine extends StatelessWidget {
  const ToCheckLine({super.key, required this.onConfirm});
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(left: 3),
        child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
          const Text('To check', style: TextStyle(fontSize: 12.5, color: C.warn)),
          TextButton(
            onPressed: onConfirm,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 32),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              tapTargetSize: MaterialTapTargetSize.padded,
              visualDensity: VisualDensity.standard,
              textStyle: Theme.of(context).textButtonTheme.style?.textStyle?.resolve({})?.copyWith(fontSize: 13.5),
            ),
            child: const Text('Confirm'),
          ),
        ]),
      );
}

class _WorkedOut extends StatelessWidget {
  const _WorkedOut({required this.name, required this.value, required this.unit});
  final String name;
  final Object? value;
  final String? unit;

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Semantics(
          label: name,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: C.muted, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              Expanded(
                child: Text(filled(value) ? '$value' : 'Fills in by itself',
                    style: TextStyle(fontSize: filled(value) ? 16.5 : 13.5, color: filled(value) ? C.ink : C.ink4, fontFeatures: tabular)),
              ),
              if (unit != null && filled(value)) Text(unit!, style: const TextStyle(fontSize: 12.5, color: C.ink4)),
            ]),
          ),
        ),
      );
}

/// Keeps what is being typed; takes over the record's value only when that changed from elsewhere (undo, import, ICU).
class _TextBox extends StatefulWidget {
  const _TextBox(
      {required this.model, required this.field, required this.name, required this.unit, required this.toCheck, required this.problem, required this.quiet});
  final RecordModel model;
  final FieldDef field;
  final String name;
  final String? unit;
  final bool toCheck, problem, quiet;
  @override
  State<_TextBox> createState() => _TextBoxState();
}

class _TextBoxState extends State<_TextBox> {
  late final _box = TextEditingController(text: _value);
  late int _seen = widget.model.outside;

  String get _value => filled(widget.model.data[widget.field.k]) ? '${widget.model.data[widget.field.k]}' : '';

  @override
  void didUpdateWidget(_TextBox old) {
    super.didUpdateWidget(old);
    if (_seen == widget.model.outside) return;
    _seen = widget.model.outside;
    if (_box.text != _value) _box.text = _value;
  }

  @override
  void dispose() {
    _box.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.field.type, number = type == 'n', long = type == 'ta';
    return KitField(
      label: widget.unit == null ? widget.name : '${widget.name}, ${widget.unit}',
      named: false,
      controller: _box,
      unit: widget.unit,
      toCheck: widget.toCheck,
      problem: widget.problem,
      quiet: widget.quiet,
      keyboard: number
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : long
              ? TextInputType.multiline
              : (widget.field.k == 'phone' ? TextInputType.phone : TextInputType.text),
      formatters: number ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))] : null,
      capitals: number ? TextCapitalization.none : TextCapitalization.sentences,
      action: long ? null : TextInputAction.next,
      minLines: long ? 3 : 1,
      maxLines: long ? 8 : 1,
      onChanged: (v) => widget.model.set(widget.field.k, number ? numOrText(v) : v),
    );
  }
}

/// A date in the same box: tap to choose, "Today" while it is empty, a cross to clear it.
class DateBox extends StatelessWidget {
  const DateBox({super.key, required this.name, required this.value, required this.onChanged, this.toCheck = false, this.problem = false});
  final String name;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool toCheck, problem;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now(), last = now.add(const Duration(days: 730)), first = DateTime(1990);
    final start = DateTime.tryParse(value ?? '') ?? now;
    final d = await showDatePicker(
        context: context, firstDate: first, lastDate: last, initialDate: start.isBefore(first) ? first : (start.isAfter(last) ? last : start));
    if (d != null) onChanged(isoDate(d));
  }

  @override
  Widget build(BuildContext context) {
    final has = filled(value);
    final line = problem ? C.red : (toCheck ? C.amber : C.borderStrong);
    return Semantics(
      label: name,
      container: true,
      explicitChildNodes: true,
      child: Material(
        color: toCheck ? const Color(0xFFFFFAEB) : C.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14), side: BorderSide(color: line, width: problem || toCheck ? 1.5 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _pick(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Row(children: [
                Expanded(
                  child: Text(has ? fmtDate(value) : 'Choose',
                      style: TextStyle(fontSize: 16.5, color: has ? C.ink : C.ink4, fontFeatures: tabular)),
                ),
                if (has)
                  IconButton(onPressed: () => onChanged(null), icon: const Icon(Icons.close, size: 20, color: C.ink4), tooltip: 'Clear date')
                else
                  TextButton(onPressed: () => onChanged(isoDate(DateTime.now())), child: const Text('Today')),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
