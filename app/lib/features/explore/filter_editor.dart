import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../calc/scores.dart' show toNum;
import '../../data/filters.dart';
import '../../data/reports.dart' show niceDate;
import '../../data/stats.dart' show fmt;
import '../../fields.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show isoDate;
import '../../widgets/kit.dart';
import 'explore_model.dart';

/// The right question for each kind of field, with the number of patients before it is used.
Future<void> editFilter(BuildContext context, ExploreModel model, String key) async {
  final answer = await kitSheet<Object>(context, plain: false, builder: (_) => _Editor(model, key));
  if (answer is Cond) model.apply(answer);
  if (answer == _remove) model.remove(key);
}

const _remove = 'remove';

String _n(double? v) => v == null ? '' : (v == v.roundToDouble() ? '${v.toInt()}' : '$v');
String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

class _Editor extends StatefulWidget {
  const _Editor(this.model, this.field);
  final ExploreModel model;
  final String field;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  String get key => widget.field;
  late final Cond? now = widget.model.filterOn(key);

  /// The patients who match the other filters.
  late final List<Map<String, Object?>> around = widget.model.around(key);
  late final int empty = around.where((d) => !filled(valueOf(key, d))).length;

  late Kind kind = kindOf(key);
  late final Set<String> picked = {...?now?.values, if (now?.op == 'filled') _has};
  late bool missing = now?.op == 'missing';
  late final low = TextEditingController(text: _n(now?.min)), high = TextEditingController(text: _n(now?.max));
  late final words = TextEditingController(text: now?.text ?? '');
  late String? preset = now?.label;
  late String? from = now?.from, to = now?.to;

  static const _has = 'has entries';

  @override
  void initState() {
    super.initState();
    // A text field with few different answers is easier to tick than to type.
    if (kind == Kind.text && now?.op != 'contains' && distinctValues(key, widget.model.all.map((r) => r.data)).length <= 40) kind = Kind.choice;
  }

  @override
  void dispose() {
    low.dispose();
    high.dispose();
    words.dispose();
    super.dispose();
  }

  Cond? get cond {
    if (missing) return Cond(key, 'missing');
    switch (kind) {
      case Kind.choice:
        return picked.isEmpty ? null : Cond(key, 'in', values: picked.toList());
      case Kind.number:
        final lo = toNum(low.text), hi = toNum(high.text);
        return lo == null && hi == null ? null : Cond(key, 'range', min: lo, max: hi, label: preset);
      case Kind.date:
        return from == null && to == null ? null : Cond(key, 'dates', from: from, to: to, label: preset);
      case Kind.text:
        return words.text.trim().isEmpty ? null : Cond(key, 'contains', text: words.text.trim());
      case Kind.list:
        return picked.contains(_has) ? Cond(key, 'filled') : null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = cond, n = c == null ? 0 : around.where(c.test).length;
    return KitSheetBody(
      footer: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 6, children: [
        FilledButton(
            onPressed: c == null ? null : () => Navigator.pop(context, c),
            child: Text(c == null ? 'Choose a value' : 'Show $n ${n == 1 ? 'patient' : 'patients'}')),
        if (now != null)
          TextButton(
              style: TextButton.styleFrom(foregroundColor: C.red),
              onPressed: () => Navigator.pop(context, _remove),
              child: const Text('Remove this filter')),
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KitSheetTitle(labelOf(key)),
        if (!missing) _question(),
        const SizedBox(height: 10),
        MergeSemantics(
          child: InkWell(
            onTap: () => setState(() => missing = !missing),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Only patients where it is missing', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
                    Text('$empty ${empty == 1 ? 'patient' : 'patients'}', style: const TextStyle(fontSize: 13.5, color: C.ink4)),
                  ]),
                ),
                Switch(value: missing, onChanged: (v) => setState(() => missing = v)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _question() => switch (kind) {
        Kind.choice => _choices(),
        Kind.number => _number(),
        Kind.date => _dates(),
        Kind.text => KitField(label: 'Contains', controller: words, hint: 'Any part of the text', autofocus: true, onChanged: (_) => setState(() {})),
        Kind.list => Align(
            alignment: Alignment.centerLeft,
            child: KitPill('Has entries', on: picked.contains(_has), onTap: () => setState(() => picked.contains(_has) ? picked.clear() : picked.add(_has)))),
      };

  Widget _choices() {
    final counts = {for (final e in distinctValues(key, around)) e.$1: e.$2};
    final known = Derived.options[key] ?? Fields.byKey[key]?.opts ?? const <String>[];
    final options = [...known, for (final k in {...counts.keys, ...picked}) if (!known.contains(k)) k];
    if (options.isEmpty) return const Text('Nobody has this filled in yet.', style: TextStyle(fontSize: 15, color: C.ink3));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Tick one or more.', style: TextStyle(fontSize: 14, color: C.ink3)),
      const SizedBox(height: 4),
      for (final o in options)
        MergeSemantics(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _tick(o),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(children: [
                Checkbox(value: picked.contains(o), onChanged: (_) => _tick(o)),
                const SizedBox(width: 4),
                Expanded(child: Text(o, style: const TextStyle(fontSize: 16))),
                Text('${counts[o] ?? 0}', style: const TextStyle(fontSize: 14, color: C.ink4, fontFeatures: tabular)),
                const SizedBox(width: 6),
              ]),
            ),
          ),
        ),
    ]);
  }

  void _tick(String o) => setState(() => picked.contains(o) ? picked.remove(o) : picked.add(o));

  Widget _number() {
    final values = [for (final d in around) if (toNum(valueOf(key, d)) case final v?) v]..sort();
    final digits = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))];
    Widget box(String label, TextEditingController c) => KitField(
        label: label,
        controller: c,
        hint: 'any',
        keyboard: const TextInputType.numberWithOptions(decimal: true, signed: true),
        formatters: digits,
        onChanged: (_) => setState(() => preset = null));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (numberPresets[key] case final list?) ...[
        KitChoices<String>(
          choices: {for (final p in list) p.$1: _capital(p.$1)},
          value: preset,
          onChanged: (name) => setState(() {
            final p = list.firstWhere((p) => p.$1 == name);
            preset = name;
            low.text = _n(p.$2);
            high.text = _n(p.$3);
          }),
        ),
        const SizedBox(height: 16),
      ],
      Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [Expanded(child: box('From', low)), Expanded(child: box('To', high))]),
      KitNote(
          Icons.info_outline,
          values.isEmpty
              ? 'Nobody has this filled in yet.'
              : 'In your data: ${fmt(values.first)} to ${fmt(values.last)}, middle value ${fmt(values[values.length ~/ 2])}, ${values.length} recorded.'),
    ]);
  }

  Widget _dates() {
    final today = DateTime.now();
    final presets = {
      'this month': (DateTime(today.year, today.month), today),
      'last 3 months': (DateTime(today.year, today.month - 2), today),
      'this year': (DateTime(today.year), today),
      'last year': (DateTime(today.year - 1), DateTime(today.year - 1, 12, 31)),
    };
    Future<void> pick({required bool start}) async {
      final d = await showDatePicker(
          context: context,
          initialDate: DateTime.tryParse((start ? from : to) ?? '') ?? today,
          firstDate: DateTime(1990),
          lastDate: today.add(const Duration(days: 365)));
      if (d == null || !mounted) return;
      setState(() {
        preset = null;
        start ? from = isoDate(d) : to = isoDate(d);
      });
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitChoices<String>(
        choices: {for (final p in presets.keys) p: _capital(p)},
        value: preset,
        onChanged: (name) => setState(() {
          preset = name;
          from = isoDate(presets[name]!.$1);
          to = isoDate(presets[name]!.$2);
        }),
      ),
      const SizedBox(height: 14),
      KitGroup(children: [
        KitRow(title: 'From', value: from == null ? 'Any day' : niceDate(from), onTap: () => pick(start: true)),
        KitRow(title: 'To', value: to == null ? 'Any day' : niceDate(to), onTap: () => pick(start: false)),
      ]),
    ]);
  }
}
