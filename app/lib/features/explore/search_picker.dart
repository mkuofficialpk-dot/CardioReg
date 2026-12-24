import 'package:flutter/material.dart';

import '../../data/filters.dart';
import '../../fields.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show isPhone;
import '../../widgets/kit.dart';

typedef PickerLine<T> = ({T value, String label, String? detail});

/// A long list under headings, found by typing. One tap picks; with [chosen] several can be ticked.
/// A page of its own on a phone, a sheet on a tablet. Null when the person leaves without a choice.
Future<List<T>?> pickFromList<T>(
  BuildContext context, {
  required String title,
  required String hint,
  required Map<String, List<PickerLine<T>>> sections,
  List<T>? chosen,
  List<T>? usual,
  bool keyboard = true,
}) {
  final phone = isPhone(context);
  final list = _Picker<T>(title: title, hint: hint, sections: sections, chosen: chosen, usual: usual, keyboard: keyboard, page: phone);
  if (!phone) {
    return kitSheet<List<T>>(context,
        plain: false, builder: (c) => SizedBox(height: MediaQuery.sizeOf(c).height * .78, child: list));
  }
  return Navigator.of(context, rootNavigator: true).push<List<T>>(MaterialPageRoute(
      fullscreenDialog: true, builder: (_) => KitTheme(child: Scaffold(backgroundColor: C.bg, body: SafeArea(bottom: false, child: list)))));
}

/// The fields as picker sections, in the order of the record.
Map<String, List<PickerLine<String>>> fieldSections(Iterable<String> keys, {List<String> first = const [], bool kinds = true}) {
  final offered = keys.toSet();
  PickerLine<String> line(String k) => (value: k, label: labelOf(k), detail: kinds ? _kind(kindOf(k)) : null);
  return {
    if (first.isNotEmpty) 'Often used': [for (final k in first) if (offered.contains(k)) line(k)],
    'Groupings': [for (final k in Derived.labels.keys) if (offered.contains(k) && !first.contains(k)) line(k)],
    for (final s in Fields.sections) s.title: [for (final f in s.fields) if (offered.contains(f.k) && !first.contains(f.k)) line(f.k)],
  };
}

String _kind(Kind k) => switch (k) {
      Kind.choice => 'Choice',
      Kind.number => 'Number',
      Kind.date => 'Date',
      Kind.text => 'Text',
      Kind.list => 'List',
    };

class _Picker<T> extends StatefulWidget {
  const _Picker({required this.title, required this.hint, required this.sections, required this.chosen, required this.usual, required this.keyboard, required this.page});
  final String title, hint;
  final Map<String, List<PickerLine<T>>> sections;
  final List<T>? chosen, usual;
  final bool keyboard, page;
  @override
  State<_Picker<T>> createState() => _PickerState<T>();
}

class _PickerState<T> extends State<_Picker<T>> {
  final search = TextEditingController();
  late final Set<T> ticked = {...?widget.chosen};
  bool get many => widget.chosen != null;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, [
        for (final s in widget.sections.values)
          for (final l in s)
            if (ticked.contains(l.value)) l.value,
      ]);

  @override
  Widget build(BuildContext context) {
    final words = search.text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final found = {
      for (final s in widget.sections.entries)
        s.key: [for (final l in s.value) if (words.every('${l.label} ${l.value}'.toLowerCase().contains)) l],
    }..removeWhere((_, v) => v.isEmpty);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.page)
        KitBar(title: widget.title, cross: true, onBack: () => Navigator.pop(context))
      else
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: KitSheetTitle(widget.title)),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: KitSearch(controller: search, hint: widget.hint, autofocus: widget.keyboard && !many, onChanged: (_) => setState(() {})),
      ),
      Expanded(
        child: found.isEmpty
            ? Center(child: Text('Nothing found for “${search.text.trim()}”.', style: const TextStyle(fontSize: 15.5, color: C.ink3)))
            : CustomScrollView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, slivers: [
                for (final s in found.entries) ...[
                  SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16), sliver: SliverToBoxAdapter(child: KitHeading(s.key))),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: KitSliverGroup(count: s.value.length, row: (_, i) => _line(s.value[i])),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: listEnd)),
              ]),
      ),
      if (many)
        BottomActions(color: widget.page ? C.bg : C.surface, centered: true, children: [
          FilledButton(onPressed: ticked.isEmpty ? null : _done, child: Text('Show ${ticked.length}')),
          if (widget.usual != null)
            TextButton(onPressed: () => setState(() => ticked..clear()..addAll(widget.usual!)), child: const Text('Back to the usual ones')),
        ]),
    ]);
  }

  Widget _line(PickerLine<T> l) {
    final on = ticked.contains(l.value);
    return MergeSemantics(
      child: KitRow(
        title: l.label,
        detail: l.detail,
        trailing: many
            ? Checkbox(value: on, onChanged: (_) => _tick(l.value))
            : rowArrow,
        onTap: () => many ? _tick(l.value) : Navigator.pop(context, [l.value]),
      ),
    );
  }

  void _tick(T v) => setState(() => ticked.contains(v) ? ticked.remove(v) : ticked.add(v));
}
