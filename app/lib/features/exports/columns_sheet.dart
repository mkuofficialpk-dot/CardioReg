import 'package:flutter/material.dart';

import '../../data/analysis.dart';
import '../../data/filters.dart';
import '../../fields.dart';
import '../../theme.dart';
import '../../widgets/kit.dart';

/// Which fields become columns, in the order of the form. Null when closed without choosing.
Future<List<String>?> pickColumns(BuildContext context, List<String> now) =>
    kitSheet<List<String>>(context, plain: false, builder: (_) => _Columns(now));

class _Columns extends StatefulWidget {
  const _Columns(this.now);
  final List<String> now;
  @override
  State<_Columns> createState() => _ColumnsState();
}

class _ColumnsState extends State<_Columns> {
  late final _picked = {...widget.now};

  static final _groups = <String, List<String>>{
    'Groupings': [...Derived.labels.keys],
    for (final s in Fields.sections) s.title: [for (final f in s.fields) f.k],
  };

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .85,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(children: [
              const Expanded(child: KitSheetTitle('Choose columns')),
              TextButton(
                onPressed: () => setState(() => _picked
                  ..clear()
                  ..addAll(defaultVariables)),
                child: const Text('Reset'),
              ),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(8, 0, 8, 16), children: [
              for (final MapEntry(key: title, value: keys) in _groups.entries) ...[
                Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: KitHeading(title)),
                for (final k in keys)
                  CheckboxListTile(
                    value: _picked.contains(k),
                    activeColor: C.blue,
                    checkboxShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                    onChanged: (v) => setState(() => v == true ? _picked.add(k) : _picked.remove(k)),
                    title: Text(labelOf(k), style: const TextStyle(fontSize: 15.5, color: C.ink)),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
              ],
            ]),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
              child: FilledButton(
                onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, [for (final k in filterableKeys()) if (_picked.contains(k)) k]),
                child: Text(_picked.isEmpty ? 'Choose at least one' : 'Use ${_picked.length} columns'),
              ),
            ),
          ),
        ]),
      );
}
