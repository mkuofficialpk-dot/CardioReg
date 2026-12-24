import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../calc/scores.dart' show toNum;
import '../data/analysis.dart';
import '../data/export_files.dart';
import '../data/filters.dart';
import '../data/share_files.dart';
import '../data/reports.dart';
import '../data/stats.dart' show fmt;
import '../domain/domain.dart';
import '../data/prefs.dart';
import '../app/services.dart';
import '../fields.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../features/exports/exports_screen.dart';
import 'quality.dart';
import 'record.dart';

/// Shared state so the group stays the same while switching between Filter and Analyse (and between tabs).
class ExploreState extends ChangeNotifier {
  static final i = ExploreState();
  Query query = const Query();
  List<CaseRecord> all = [];
  bool loaded = false;
  String mode = 'describe';
  String? split = 'sex';
  String? outcomeSplit;
  List<String> vars = [...defaultVariables];

  List<CaseRecord> get matches => all.where((r) => query.test(r.data)).toList();

  void set(Query q) {
    query = q;
    notifyListeners();
  }

  void touch() => notifyListeners();
}

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key, required this.person});
  final Person person;
  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> with UsesServices {
  final st = ExploreState.i;
  String tab = 'filter';
  List<Map<String, Object?>> saved = [];
  bool showTip = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final recs = await app.patients.all(widget.person);
    final cs = await app.groups.all();
    final tipSeen = await Prefs.get('explore_tip_seen') == '1';
    st.all = recs;
    st.loaded = true;
    if (!mounted) return;
    setState(() {
      saved = cs;
      showTip = !tipSeen;
    });
    st.touch();
  }

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.fromLTRB(phone ? 16 : 32, phone ? 16 : 26, phone ? 16 : 32, 12),
          child: () {
            final title = const Text('Explore', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.3));
            final seg = Segmented(
              options: const ['Filter', 'Analyse', 'Quality'],
              value: const {'filter': 'Filter', 'analyse': 'Analyse', 'quality': 'Quality'}[tab],
              clearable: false,
              expand: phone,
              onChanged: (v) => setState(() => tab = v!.toLowerCase()),
            );
            return phone
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [title, const SizedBox(height: 12), seg])
                : Row(children: [Expanded(child: title), seg]);
          }(),
        ),
        Expanded(
          child: !st.loaded
              ? const Center(child: CircularProgressIndicator())
              : st.all.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text('Add patients first. Filters and analysis work on your records.',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: C.ink3)),
                      ),
                    )
                  : tab == 'quality'
                      ? QualityView(person: widget.person, records: st.matches, onChanged: _load)
                      : tab == 'filter'
                      ? _FilterTab(
                          person: widget.person,
                          saved: saved,
                          showTip: showTip,
                          onTipDone: () {
                            Prefs.set('explore_tip_seen', '1');
                            setState(() => showTip = false);
                          },
                          onSavedChanged: _load,
                          onAnalyse: () => setState(() => tab = 'analyse'),
                        )
                      : _AnalyseTab(person: widget.person, onChangeGroup: () => setState(() => tab = 'filter'), saved: saved),
        ),
      ]),
    );
  }
}

// ───────────────────────────── Filter ─────────────────────────────

class _FilterTab extends StatelessWidget {
  const _FilterTab(
      {required this.person,
      required this.saved,
      required this.showTip,
      required this.onTipDone,
      required this.onSavedChanged,
      required this.onAnalyse});
  final Person person;
  final List<Map<String, Object?>> saved;
  final bool showTip;
  final VoidCallback onTipDone, onSavedChanged, onAnalyse;

  static const quick = ['procedure_category', Derived.year, 'urgency', 'sex', Derived.ageGroup, 'surgeon', Derived.died];

  static final examples = <(String, Query)>[
    ('Over 70', const Query([Cond(Derived.ageGroup, 'in', values: ['70+'])])),
    ('Emergency or salvage', const Query([Cond('urgency', 'in', values: ['Emergency', 'Salvage'])])),
    ('Mechanical valves', const Query([Cond('valve_type', 'in', values: ['Mechanical'])])),
    ('Low EF (30% or less)', const Query([Cond('lvef', 'range', max: 30, label: '30% or less')])),
    ('Died', const Query([Cond(Derived.died, 'in', values: ['Yes'])])),
  ];

  @override
  Widget build(BuildContext context) {
    final st = ExploreState.i;
    final phone = isPhone(context);
    final q = st.query;
    final m = st.matches;
    final pad = EdgeInsets.symmetric(horizontal: phone ? 16 : 32);

    // Patients left out only because the filtered field is empty (AND mode).
    final missingNotes = <String>[];
    if (!q.any) {
      for (final c in q.conds.where((c) => c.needsValue)) {
        final others = Query([for (final x in q.conds) if (x != c) x]);
        final n = st.all.where((r) => others.test(r.data) && !filled(valueOf(c.key, r.data))).length;
        if (n > 0) missingNotes.add('$n ${n == 1 ? 'patient has' : 'patients have'} no ${labelOf(c.key)} recorded and ${n == 1 ? 'is' : 'are'} left out.');
      }
    }

    final header = <Widget>[
      if (showTip)
        Padding(
          padding: pad.copyWith(bottom: 12),
          child: _Tip(onDone: onTipDone),
        ),
      Padding(
        padding: pad,
        child: Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Semantics(
                liveRegion: true,
                child: Text('${m.length}',
                    style: const TextStyle(fontSize: 40, height: 1, fontWeight: FontWeight.w700, fontFeatures: tabular)),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('of ${st.all.length} patients', style: const TextStyle(fontSize: 16, color: C.ink3)),
              ),
              const Spacer(),
              if (q.conds.length >= 2)
                Segmented(
                  options: const ['Match all', 'Match any'],
                  value: q.any ? 'Match any' : 'Match all',
                  clearable: false,
                  onChanged: (v) => st.set(q.withAny(v == 'Match any')),
                ),
            ]),
            const SizedBox(height: 8),
            Text(q.describe(), style: const TextStyle(fontSize: 15, color: C.ink2, height: 1.4)),
            for (final n in missingNotes) ...[
              const SizedBox(height: 6),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.info_outline, size: 18, color: C.amberInk),
                const SizedBox(width: 6),
                Expanded(child: Text(n, style: const TextStyle(fontSize: 13, color: C.amberInk))),
              ]),
            ],
            const SizedBox(height: 14),
            Wrap(spacing: 10, runSpacing: 10, children: [
              FilledButton.icon(
                onPressed: m.isEmpty ? null : onAnalyse,
                icon: const Icon(Icons.insights_outlined),
                label: const Text('Analyse this group'),
              ),
              OutlinedButton.icon(
                onPressed: m.isEmpty
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => ExportsScreen(person: person, records: m, groupLabel: q.describe()))),
                icon: const Icon(Icons.ios_share),
                label: const Text('Export'),
              ),
              if (!q.isEmpty)
                OutlinedButton.icon(
                  onPressed: () => _save(context),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Save group'),
                ),
              if (!q.isEmpty)
                TextButton(
                  onPressed: () {
                    final old = q;
                    st.set(const Query());
                    toast(context, 'Filters cleared.', action: 'Undo', onAction: () => st.set(old));
                  },
                  child: const Text('Clear all'),
                ),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 18),
      Padding(
        padding: pad,
        child: const Text('Filters', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ),
      const SizedBox(height: 10),
      Padding(
        padding: pad,
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < q.conds.length; i++)
            _ActiveChip(
              text: q.conds[i].describe(),
              onTap: () => _edit(context, q.conds[i].key, index: i),
              onRemove: () {
                final old = q;
                st.set(q.without(i));
                toast(context, 'Filter removed.', action: 'Undo', onAction: () => st.set(old));
              },
            ),
          for (final k in quick)
            if (!q.conds.any((c) => c.key == k)) _QuickChip(label: labelOf(k), onTap: () => _edit(context, k)),
          ActionChip(
            avatar: const Icon(Icons.add, size: 20, color: C.blue),
            label: const Text('Add filter', style: TextStyle(fontWeight: FontWeight.w600, color: C.blue)),
            shape: const StadiumBorder(side: BorderSide(color: C.blue)),
            backgroundColor: C.blueSoft,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            onPressed: () => _add(context),
          ),
        ]),
      ),
      const SizedBox(height: 18),
      Padding(
        padding: pad,
        child: Text(saved.isEmpty ? 'Example groups' : 'Saved groups', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ),
      const SizedBox(height: 10),
      SizedBox(
        height: 48,
        child: ListView(scrollDirection: Axis.horizontal, padding: pad, children: [
          if (saved.isEmpty)
            for (final e in examples) ...[
              Pill(label: e.$1, selected: false, onTap: () => st.set(e.$2)),
              const SizedBox(width: 8),
            ]
          else
            for (final s in saved) ...[
              InputChip(
                label: Text('${s['name']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                avatar: const Icon(Icons.bookmark_outline, size: 18),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                onPressed: () => st.set(Query.fromJson(s['rules'] as String)),
                onDeleted: () async {
                  final app = context.services;
                  final ok = await confirm(context, 'Delete “${s['name']}”?', 'Only the saved filter is deleted. No patient data changes.', 'Delete');
                  if (ok) {
                    await app.groups.delete(s['id'] as String, person);
                    onSavedChanged();
                  }
                },
                deleteButtonTooltipMessage: 'Delete saved group',
              ),
              const SizedBox(width: 8),
            ],
        ]),
      ),
      const SizedBox(height: 18),
      Padding(
        padding: pad,
        child: Text(m.isEmpty ? 'No patients match' : 'Patients in this group',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ),
      const SizedBox(height: 8),
    ];

    return ListView.builder(
      // + the phone's floating bottom bar, so the last row can scroll clear of it.
      padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
      itemCount: header.length + m.length,
      itemBuilder: (context, i) {
        if (i < header.length) return header[i];
        final r = m[i - header.length];
        return Padding(padding: pad, child: _PatientRow(record: r, person: person, onBack: () => st.touch()));
      },
    );
  }

  Future<void> _save(BuildContext context) async {
    final app = context.services;
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Save this group', style: TextStyle(fontWeight: FontWeight.w700)),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ExploreState.i.query.describe(), style: const TextStyle(fontSize: 14, color: C.ink3)),
            const SizedBox(height: 14),
            TextField(
              controller: c,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Diabetic CABG, low EF'),
              onSubmitted: (t) => Navigator.pop(d, t),
            ),
            const SizedBox(height: 10),
            const Text('Saved groups are rules: new patients who match are included automatically.',
                style: TextStyle(fontSize: 13, color: C.ink3)),
          ]),
        ),
        actions: [
          OutlinedButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Save')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    await app.groups.save(name, ExploreState.i.query.toJson(), person);
    onSavedChanged();
    if (context.mounted) toast(context, 'Saved “${name.trim()}”.');
  }

  Future<void> _add(BuildContext context) async {
    final key = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => const _FieldPicker(),
    );
    if (key != null && context.mounted) _edit(context, key);
  }

  Future<void> _edit(BuildContext context, String key, {int? index}) async {
    final st = ExploreState.i;
    final existing = index != null ? st.query.conds[index] : st.query.conds.where((c) => c.key == key).firstOrNull;
    final res = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _CondEditor(fieldKey: key, existing: existing),
    );
    if (res is Cond) {
      final i = st.query.conds.indexWhere((c) => c.key == key);
      st.set(st.query.withCond(res, replace: i >= 0 ? i : null));
    } else if (res == 'remove') {
      final i = st.query.conds.indexWhere((c) => c.key == key);
      if (i >= 0) st.set(st.query.without(i));
    }
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.onDone});
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        decoration: BoxDecoration(color: C.blueSoft, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.lightbulb_outline, color: C.blue),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'How Explore works\n'
                '1 · Tap a filter (or Add filter for any of the 225 fields). The count updates instantly.\n'
                '2 · Tap Analyse this group for tables, comparisons, outcome rates and trends.\n'
                '3 · Export the group or the analysis as Excel, CSV or PDF.',
                style: TextStyle(fontSize: 14, color: C.ink2, height: 1.55),
              ),
            ),
          ]),
          Align(alignment: Alignment.centerRight, child: TextButton(onPressed: onDone, child: const Text('Got it'))),
        ]),
      );
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ActionChip(
        label: Text(label, style: const TextStyle(fontSize: 15, color: C.ink2)),
        avatar: const Icon(Icons.expand_more, size: 18, color: C.ink3),
        shape: const StadiumBorder(side: BorderSide(color: C.borderStrong)),
        backgroundColor: C.surface,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        onPressed: onTap,
      );
}

class _ActiveChip extends StatelessWidget {
  const _ActiveChip({required this.text, required this.onTap, required this.onRemove});
  final String text;
  final VoidCallback onTap, onRemove;
  @override
  Widget build(BuildContext context) => InputChip(
        label: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.blueDark)),
        backgroundColor: C.blueSoft,
        shape: const StadiumBorder(side: BorderSide(color: C.blue)),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        onPressed: onTap,
        onDeleted: onRemove,
        deleteIconColor: C.blueDark,
        deleteButtonTooltipMessage: 'Remove filter',
      );
}

class _PatientRow extends StatelessWidget {
  const _PatientRow({required this.record, required this.person, required this.onBack});
  final CaseRecord record;
  final Person person;
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) {
    final d = record.data;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: C.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecordScreen(record: record, person: person)));
            onBack();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(record.name.isEmpty ? 'No name' : record.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                      [
                        record.mrn,
                        [d['age'], d['sex']].where(filled).join(' '),
                        record.procedure,
                        if (record.surgeryDate.isNotEmpty) niceDate(record.surgeryDate),
                      ].where((e) => e.isNotEmpty).join(' · '),
                      style: const TextStyle(fontSize: 13, color: C.ink3)),
                ]),
              ),
              if (filled(d['euroscore2'])) Text('ES II ${d['euroscore2']}%', style: const TextStyle(fontSize: 13, color: C.ink3)),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right, color: C.ink4),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Search-first list of every field, grouped like the record.
class _FieldPicker extends StatefulWidget {
  const _FieldPicker({this.multi = false, this.selected = const [], this.only});
  final bool multi;
  final List<String> selected;
  final List<String>? only;
  @override
  State<_FieldPicker> createState() => _FieldPickerState();
}

class _FieldPickerState extends State<_FieldPicker> {
  String q = '';
  late final Set<String> chosen = {...widget.selected};

  @override
  Widget build(BuildContext context) {
    final keys = widget.only ?? filterableKeys();
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    bool hit(String k) => words.every((w) => labelOf(k).toLowerCase().contains(w) || k.contains(w));
    final groups = <String, List<String>>{
      'Groupings': [for (final k in Derived.labels.keys) if (keys.contains(k) && hit(k)) k],
      for (final s in Fields.sections) s.title: [for (final f in s.fields) if (keys.contains(f.k) && hit(f.k)) f.k],
    }..removeWhere((_, v) => v.isEmpty);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .85,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.multi ? 'Choose variables' : 'Add a filter', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            TextField(
              autofocus: !widget.multi,
              onChanged: (v) => setState(() => q = v),
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search any field, e.g. creatinine, graft, AKI'),
            ),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
            for (final g in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                child: Text(g.key.toUpperCase(),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: C.ink3, letterSpacing: .5)),
              ),
              for (final k in g.value)
                widget.multi
                    ? CheckboxListTile(
                        value: chosen.contains(k),
                        onChanged: (v) => setState(() => v == true ? chosen.add(k) : chosen.remove(k)),
                        title: Text(labelOf(k), style: const TextStyle(fontSize: 15)),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                      )
                    : ListTile(
                        minTileHeight: 52,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                        title: Text(labelOf(k), style: const TextStyle(fontSize: 15)),
                        trailing: Text(_kindLabel(kindOf(k)), style: const TextStyle(fontSize: 12, color: C.ink4)),
                        onTap: () => Navigator.pop(context, k),
                      ),
            ],
            if (groups.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('No field matches.', style: TextStyle(color: C.ink3))),
          ]),
        ),
        if (widget.multi)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Row(children: [
                TextButton(onPressed: () => setState(() => chosen..clear()..addAll(defaultVariables)), child: const Text('Reset')),
                const Spacer(),
                FilledButton(
                  onPressed: chosen.isEmpty ? null : () => Navigator.pop(context, [for (final k in keys) if (chosen.contains(k)) k]),
                  child: Text('Use ${chosen.length}'),
                ),
              ]),
            ),
          ),
      ]),
    );
  }

  static String _kindLabel(Kind k) => switch (k) {
        Kind.choice => 'choice',
        Kind.number => 'number',
        Kind.date => 'date',
        Kind.text => 'text',
        Kind.list => 'list',
      };
}

/// The right control for each kind of field, with a live patient count before applying.
class _CondEditor extends StatefulWidget {
  const _CondEditor({required this.fieldKey, this.existing});
  final String fieldKey;
  final Cond? existing;
  @override
  State<_CondEditor> createState() => _CondEditorState();
}

class _CondEditorState extends State<_CondEditor> {
  late final String key = widget.fieldKey;
  late Kind kind = kindOf(key);
  late Set<String> picked = {...?widget.existing?.values};
  late bool missing = widget.existing?.op == 'missing';
  late final minC = TextEditingController(text: _n(widget.existing?.min));
  late final maxC = TextEditingController(text: _n(widget.existing?.max));
  late final textC = TextEditingController(text: widget.existing?.text ?? '');
  String? presetLabel;
  String? from, to;

  static String _n(double? v) => v == null ? '' : (v == v.roundToDouble() ? '${v.toInt()}' : '$v');

  /// Records that match every other filter (counts shown in this editor are within that context).
  List<Map<String, Object?>> get _context {
    final st = ExploreState.i;
    final others = Query([for (final c in st.query.conds) if (c.key != key) c], st.query.any);
    return [for (final r in st.all) if (others.isEmpty || others.test(r.data)) r.data];
  }

  @override
  void initState() {
    super.initState();
    from = widget.existing?.from;
    to = widget.existing?.to;
    presetLabel = widget.existing?.label;
    if (kind == Kind.text && distinctValues(key, ExploreState.i.all.map((r) => r.data)).length <= 40 && widget.existing?.op != 'contains') {
      kind = Kind.choice;
    }
  }

  Cond? get cond {
    if (missing) return Cond(key, 'missing');
    switch (kind) {
      case Kind.choice:
        return picked.isEmpty ? null : Cond(key, 'in', values: picked.toList());
      case Kind.number:
        final lo = toNum(minC.text), hi = toNum(maxC.text);
        return lo == null && hi == null ? null : Cond(key, 'range', min: lo, max: hi, label: presetLabel);
      case Kind.date:
        return from == null && to == null ? null : Cond(key, 'dates', from: from, to: to, label: presetLabel);
      case Kind.text:
        return textC.text.trim().isEmpty ? null : Cond(key, 'contains', text: textC.text.trim());
      case Kind.list:
        return picked.isEmpty ? null : Cond(key, picked.first == 'has' ? 'filled' : 'missing');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctx = _context;
    final c = cond;
    final count = c == null ? null : ctx.where(c.test).length;
    final nMissing = ctx.where((d) => !filled(valueOf(key, d))).length;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .85),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(labelOf(key), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (!missing) _body(ctx),
                const SizedBox(height: 12),
                if (kind != Kind.list)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: missing,
                    onChanged: (v) => setState(() => missing = v == true),
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text('Only patients with this field missing ($nMissing)', style: const TextStyle(fontSize: 15)),
                  ),
              ]),
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.border))),
              child: Row(children: [
                if (widget.existing != null)
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: C.red),
                    onPressed: () => Navigator.pop(context, 'remove'),
                    child: const Text('Remove filter'),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: c == null ? null : () => Navigator.pop(context, c),
                  child: Text(count == null ? 'Choose a value' : 'Show $count ${count == 1 ? 'patient' : 'patients'}'),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _body(List<Map<String, Object?>> ctx) {
    switch (kind) {
      case Kind.choice:
        final counts = {for (final e in distinctValues(key, ctx)) e.$1: e.$2};
        final opts = <String>[
          ...?Derived.options[key],
          ...?Fields.byKey[key]?.opts,
          for (final k in counts.keys)
            if (!(Derived.options[key] ?? Fields.byKey[key]?.opts ?? const []).contains(k)) k,
        ];
        if (opts.isEmpty) return const Text('No values recorded yet.', style: TextStyle(color: C.ink3));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Tap one or more. Patients matching any of them are included.', style: TextStyle(fontSize: 13, color: C.ink3)),
          const SizedBox(height: 6),
          for (final o in opts)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: picked.contains(o),
              onChanged: (v) => setState(() => v == true ? picked.add(o) : picked.remove(o)),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(o, style: const TextStyle(fontSize: 16)),
              secondary: Text('${counts[o] ?? 0}', style: const TextStyle(fontSize: 14, color: C.ink3, fontFeatures: tabular)),
            ),
        ]);
      case Kind.number:
        final vals = [for (final d in ctx) if (toNum(valueOf(key, d)) case final v?) v]..sort();
        final presets = numberPresets[key] ?? const <(String, double?, double?)>[];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (vals.isNotEmpty)
            Text('In your data: ${fmt(vals.first)} to ${fmt(vals.last)} · median ${fmt(vals[vals.length ~/ 2])} · ${vals.length} recorded',
                style: const TextStyle(fontSize: 13, color: C.ink3)),
          if (presets.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final p in presets)
                Pill(
                  label: p.$1,
                  selected: presetLabel == p.$1,
                  onTap: () => setState(() {
                    presetLabel = p.$1;
                    minC.text = _n(p.$2);
                    maxC.text = _n(p.$3);
                  }),
                ),
            ]),
          ],
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: TextField(
                controller: minC,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: const InputDecoration(labelText: 'From (at least)'),
                onChanged: (_) => setState(() => presetLabel = null),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: maxC,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: const InputDecoration(labelText: 'To (at most)'),
                onChanged: (_) => setState(() => presetLabel = null),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          const Text('Leave one side empty for “or more” / “or less”.', style: TextStyle(fontSize: 13, color: C.ink3)),
        ]);
      case Kind.date:
        final now = DateTime.now();
        final presets = <(String, DateTime, DateTime)>[
          ('this month', DateTime(now.year, now.month, 1), now),
          ('last 3 months', DateTime(now.year, now.month - 2, 1), now),
          ('this year', DateTime(now.year, 1, 1), now),
          ('last year', DateTime(now.year - 1, 1, 1), DateTime(now.year - 1, 12, 31)),
        ];
        Future<void> pick(bool isFrom) async {
          final d = await showDatePicker(
              context: context,
              initialDate: DateTime.tryParse((isFrom ? from : to) ?? '') ?? now,
              firstDate: DateTime(1990),
              lastDate: now.add(const Duration(days: 365)));
          if (d != null) {
            setState(() {
              presetLabel = null;
              if (isFrom) {
                from = isoDate(d);
              } else {
                to = isoDate(d);
              }
            });
          }
        }

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in presets)
              Pill(
                label: p.$1[0].toUpperCase() + p.$1.substring(1),
                selected: presetLabel == p.$1,
                onTap: () => setState(() {
                  presetLabel = p.$1;
                  from = isoDate(p.$2);
                  to = isoDate(p.$3);
                }),
              ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => pick(true), child: Text(from == null ? 'From: any' : 'From ${niceDate(from)}'))),
            const SizedBox(width: 12),
            Expanded(child: OutlinedButton(onPressed: () => pick(false), child: Text(to == null ? 'To: any' : 'To ${niceDate(to)}'))),
          ]),
        ]);
      case Kind.text:
        return TextField(
          controller: textC,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Contains', hintText: 'Any part of the text'),
          onChanged: (_) => setState(() {}),
        );
      case Kind.list:
        return Wrap(spacing: 8, children: [
          Pill(label: 'Has entries', selected: picked.contains('has'), onTap: () => setState(() => picked = {'has'})),
          Pill(label: 'Empty', selected: picked.contains('none'), onTap: () => setState(() => picked = {'none'})),
        ]);
    }
  }
}

// ───────────────────────────── Analyse ─────────────────────────────

class _AnalyseTab extends StatefulWidget {
  const _AnalyseTab({required this.person, required this.onChangeGroup, required this.saved});
  final Person person;
  final VoidCallback onChangeGroup;
  final List<Map<String, Object?>> saved;
  @override
  State<_AnalyseTab> createState() => _AnalyseTabState();
}

class _AnalyseTabState extends State<_AnalyseTab> with UsesServices {
  final st = ExploreState.i;

  static const modes = [
    ('describe', 'Describe'),
    ('compare', 'Compare'),
    ('outcomes', 'Outcomes'),
    ('trends', 'Trends'),
    ('risk', 'Risk check'),
  ];

  Analysis _run(List<Map<String, Object?>> g) {
    switch (st.mode) {
      case 'compare':
        final k = st.split ?? 'sex';
        if (k.startsWith('cohort:')) {
          final s = widget.saved.firstWhere((x) => 'cohort:${x['id']}' == k, orElse: () => const {});
          if (s.isEmpty) return compare(const {}, st.vars, splitLabel: 'saved group');
          final q = Query.fromJson(s['rules'] as String);
          return compare({
            '${s['name']}': [for (final d in g) if (q.test(d)) d],
            'Everyone else': [for (final d in g) if (!q.test(d)) d],
          }, st.vars, splitLabel: '${s['name']}');
        }
        return compare(splitBy(k, g), st.vars, splitLabel: labelOf(k));
      case 'outcomes':
        final k = st.outcomeSplit;
        return outcomes(k == null ? {'All': g} : splitBy(k, g), outcomeKeys());
      case 'trends':
        return trends(g);
      case 'risk':
        return riskCheck(g);
      default:
        return describe(g, st.vars);
    }
  }

  Future<void> _pickVars() async {
    final r = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => _FieldPicker(multi: true, selected: st.vars, only: [
        for (final k in filterableKeys())
          if (kindOf(k) == Kind.number || kindOf(k) == Kind.choice) k,
      ]),
    );
    if (r is List<String>) {
      st.vars = r;
      st.touch();
    }
  }

  Future<void> _pickSplit({required bool outcome}) async {
    final options = <(String?, String)>[
      if (outcome) (null, 'No split (whole group)'),
      if (!outcome) for (final s in widget.saved) ('cohort:${s['id']}', 'Saved group: ${s['name']} vs everyone else'),
      for (final k in splitKeys()) (k, labelOf(k)),
    ];
    String q = '';
    final r = await showModalBottomSheet<(String?, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: C.surface,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final shown = options.where((o) => o.$2.toLowerCase().contains(q.toLowerCase())).toList();
          return SizedBox(
            height: MediaQuery.sizeOf(c).height * .8,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Split groups by', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  TextField(
                    onChanged: (v) => set(() => q = v),
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search, e.g. pump, diabetes, age'),
                  ),
                ]),
              ),
              Expanded(
                child: ListView(children: [
                  for (final o in shown)
                    ListTile(
                      minTileHeight: 52,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                      title: Text(o.$2, style: const TextStyle(fontSize: 15)),
                      onTap: () => Navigator.pop(c, o),
                    ),
                ]),
              ),
            ]),
          );
        },
      ),
    );
    if (r == null) return;
    if (outcome) {
      st.outcomeSplit = r.$1;
    } else {
      st.split = r.$1;
    }
    st.touch();
  }

  String _splitName(String? k) {
    if (k == null) return 'No split';
    if (k.startsWith('cohort:')) {
      final s = widget.saved.where((x) => 'cohort:${x['id']}' == k).firstOrNull;
      return s == null ? 'Saved group' : '${s['name']} vs rest';
    }
    return labelOf(k);
  }

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final pad = EdgeInsets.symmetric(horizontal: phone ? 16 : 32);
    final g = st.matches.map((r) => r.data).toList();
    final a = g.isEmpty ? null : _run(g);
    return ListView(padding: EdgeInsets.only(bottom: 28 + MediaQuery.paddingOf(context).bottom), children: [
      Padding(
        padding: pad,
        child: Panel(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(children: [
            const Icon(Icons.groups_outlined, color: C.blue),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${g.length} patients', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                Text(st.query.describe(), style: const TextStyle(fontSize: 13, color: C.ink3), maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
            TextButton(onPressed: widget.onChangeGroup, child: const Text('Change group')),
          ]),
        ),
      ),
      const SizedBox(height: 14),
      SizedBox(
        height: 52,
        child: ListView(scrollDirection: Axis.horizontal, padding: pad, children: [
          Segmented(
            options: [for (final m in modes) m.$2],
            value: modes.firstWhere((m) => m.$1 == st.mode).$2,
            clearable: false,
            onChanged: (v) {
              st.mode = modes.firstWhere((m) => m.$2 == v).$1;
              st.touch();
            },
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Padding(
        padding: pad,
        child: Wrap(spacing: 10, runSpacing: 10, children: [
          if (st.mode == 'compare')
            OutlinedButton.icon(
                onPressed: () => _pickSplit(outcome: false),
                icon: const Icon(Icons.call_split),
                label: Text('Split by: ${_splitName(st.split)}')),
          if (st.mode == 'outcomes')
            OutlinedButton.icon(
                onPressed: () => _pickSplit(outcome: true),
                icon: const Icon(Icons.call_split),
                label: Text(st.outcomeSplit == null ? 'Split by: none' : 'Split by: ${_splitName(st.outcomeSplit)}')),
          if (st.mode == 'describe' || st.mode == 'compare')
            OutlinedButton.icon(onPressed: _pickVars, icon: const Icon(Icons.tune), label: Text('Variables · ${st.vars.length}')),
        ]),
      ),
      if (a == null)
        const Padding(
          padding: EdgeInsets.all(32),
          child: Text('No patients in this group. Change the filters.', textAlign: TextAlign.center, style: TextStyle(color: C.ink3)),
        )
      else ...[
        if (a.findings.isNotEmpty)
          Padding(
            padding: pad.copyWith(top: 14),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: C.blueSoft, borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Key findings', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.blueDark)),
                const SizedBox(height: 6),
                for (final f in a.findings)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('• $f', style: const TextStyle(fontSize: 14, color: C.ink, height: 1.4)),
                  ),
              ]),
            ),
          ),
        if (st.mode == 'trends' || st.mode == 'risk')
          Padding(padding: pad.copyWith(top: 14), child: _Chart(analysis: a, mode: st.mode)),
        Padding(padding: pad.copyWith(top: 14), child: _TableView(table: a.table)),
        for (final n in a.notes)
          Padding(
            padding: pad.copyWith(top: 8),
            child: Text(n, style: const TextStyle(fontSize: 13, color: C.ink3, height: 1.4)),
          ),
        Padding(
          padding: pad.copyWith(top: 18),
          child: Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton.icon(
              onPressed: () async {
                final bytes = await analysisPdf(a,
                    group: '${st.query.describe()} · ${g.length} patients',
                    unit: await Prefs.get('unit_name') ?? '',
                    by: widget.person.name);
                await shareBytes(bytes, 'CardioReg-${st.mode}-${isoDate(DateTime.now())}.pdf', a.table.title);
                await app.audit.add(widget.person, 'analysis exported', detail: '${a.table.title} · PDF');
              },
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('PDF report'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await shareBytes(csvFile(a.table), 'CardioReg-${st.mode}-${isoDate(DateTime.now())}.csv', a.table.title);
                await app.audit.add(widget.person, 'analysis exported', detail: '${a.table.title} · CSV');
              },
              icon: const Icon(Icons.table_view_outlined),
              label: const Text('CSV'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: toTsv(a)));
                if (context.mounted) toast(context, 'Copied. Paste into Excel, ChatGPT or Claude.');
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy'),
            ),
            OutlinedButton.icon(
              onPressed: () => _askClaude(g.length),
              icon: const Icon(Icons.auto_awesome_outlined),
              label: const Text('Ask Claude'),
            ),
          ]),
        ),
      ],
    ]);
  }

  /// Copies an anonymised data table plus a ready question, then opens Claude. Names and MR numbers are never included.
  Future<void> _askClaude(int n) async {
    const questions = [
      ('Describe this group', 'Describe this cohort as a Table 1 (mean ± SD or median [IQR] for numbers, n (%) for categories), then summarise the key features in plain language.'),
      ('Compare groups', 'Compare clinically meaningful subgroups in this data (for example by procedure, pump use or diabetes). Choose the correct statistical test for each variable and report p-values and effect sizes.'),
      ('What predicts the outcome', 'Which variables are associated with death, AKI or prolonged ICU stay? Use univariate tests first, then a multivariable logistic regression only if the number of events allows it. State the limitations clearly.'),
      ('Draft methods and results', 'Write a methods and results section in journal style for a study based on this data, including the statistical methods used.'),
    ];
    final pick = await showOptionSheet<int>(
      context,
      title: 'Ask Claude about this group',
      message: '$n patients · ${st.vars.length} variables. Names, MR numbers, phone numbers and guardian names are always removed — patients appear as case codes.',
      options: [for (var i = 0; i < questions.length; i++) SheetOption(i, Icons.chat_bubble_outline, questions[i].$1, primary: i == 0)],
    );
    if (pick == null) return;
    final recs = st.matches;
    final table = customTable(recs, [...st.vars, for (final k in outcomeKeys()) if (!st.vars.contains(k)) k],
        hideNames: true, codes: caseCodes(st.all));
    final csv = toCsv(table).replaceFirst('\uFEFF', '');
    final prompt = StringBuffer()
      ..writeln('You are helping a cardiac surgeon analyse registry data from his unit.')
      ..writeln()
      ..writeln('Question: ${questions[pick].$2}')
      ..writeln()
      ..writeln('Group: ${st.query.describe()} (${recs.length} patients).')
      ..writeln('Data below is CSV, one row per operation. Empty cells mean not recorded. Patients are anonymous case codes.')
      ..writeln()
      ..write(csv);
    await Clipboard.setData(ClipboardData(text: prompt.toString()));
    await app.audit.add(widget.person, 'sent to Claude', detail: '${questions[pick].$1} · ${recs.length} patients · anonymous');
    if (!mounted) return;
    toast(context, 'Copied. In Claude, paste it into a new chat and send.');
    await launchUrl(Uri.parse('https://claude.ai/new'), mode: LaunchMode.externalApplication);
  }
}

class _TableView extends StatelessWidget {
  const _TableView({required this.table});
  final Table2 table;
  @override
  Widget build(BuildContext context) {
    final first = isPhone(context) ? 150.0 : 220.0;
    return Container(
      decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.border)),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          columnWidths: {0: FixedColumnWidth(first)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              decoration: const BoxDecoration(color: Color(0xFFF9FAFB)),
              children: [
                for (final h in table.headers)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    child: Text(h, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.ink2)),
                  ),
              ],
            ),
            for (final r in table.rows)
              TableRow(
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.divider))),
                children: [
                  for (var i = 0; i < table.headers.length; i++)
                    Padding(
                      padding: EdgeInsets.fromLTRB(i == 0 && '${r[i]}'.startsWith('    ') ? 28 : 12, 10, 12, 10),
                      child: Text(
                        i < r.length ? '${r[i] ?? ''}'.trim() : '',
                        style: TextStyle(
                          fontSize: 14,
                          fontFeatures: tabular,
                          color: i == 0 && '${r[i]}'.startsWith('    ') ? C.ink3 : C.ink,
                          fontWeight: table.headers[i] == 'p' && _sig(r[i]) ? FontWeight.w700 : FontWeight.w400,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  static bool _sig(Object? p) {
    final s = '$p';
    if (s == '<0.001') return true;
    final v = double.tryParse(s);
    return v != null && v < 0.05;
  }
}

/// Simple bar chart for Trends (operations per year) and Risk check (observed vs expected).
class _Chart extends StatelessWidget {
  const _Chart({required this.analysis, required this.mode});
  final Analysis analysis;
  final String mode;

  static double _pct(Object? v) => double.tryParse('$v'.replaceAll('%', '')) ?? 0;

  @override
  Widget build(BuildContext context) {
    final rows = analysis.table.rows.where((r) => r.first != 'All').toList();
    if (rows.isEmpty) return const SizedBox.shrink();
    // (label, value, expected, patients). A band with no patients is shown as "no patients", never as 0%.
    final bars = <(String, double, double?, int)>[
      for (final r in rows)
        mode == 'trends'
            ? ('${r[0]}', (r[1] as num).toDouble(), null, (r[1] as num).toInt())
            : ('${r[0]}', _pct(r[2]), _pct(r[3]), (r[1] as num).toInt()),
    ];
    final top = bars.fold<double>(0, (m, b) => [m, b.$2, b.$3 ?? 0].reduce((x, y) => x > y ? x : y));
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(mode == 'trends' ? 'Operations per year' : 'In-hospital mortality: observed vs expected',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        if (mode == 'risk')
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Row(children: [
              _Key(color: C.blue, label: 'Observed'),
              SizedBox(width: 16),
              _Key(color: Color(0xFFF5A524), label: 'Expected (EuroSCORE II)'),
            ]),
          ),
        const SizedBox(height: 12),
        SizedBox(
          height: 170,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final b in bars)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (b.$4 == 0)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text('no patients', style: TextStyle(fontSize: 11, color: C.ink3), textAlign: TextAlign.center),
                      )
                    else
                      Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [
                        _Bar(value: b.$2, top: top, color: C.blue, suffix: mode == 'risk' ? '%' : ''),
                        if (b.$3 != null) ...[const SizedBox(width: 4), _Bar(value: b.$3!, top: top, color: const Color(0xFFF5A524), suffix: '%')],
                      ]),
                    const SizedBox(height: 6),
                    Text(b.$1, style: const TextStyle(fontSize: 12, color: C.ink3), textAlign: TextAlign.center, maxLines: 2),
                    if (mode == 'risk') Text('n=${b.$4}', style: const TextStyle(fontSize: 11, color: C.ink3, fontFeatures: tabular)),
                  ]),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.top, required this.color, this.suffix = ''});
  final double value, top;
  final Color color;
  final String suffix;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${fmt(value)}$suffix', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, fontFeatures: tabular)),
        const SizedBox(height: 3),
        Container(
          width: 22,
          height: top <= 0 ? 2 : (110 * value / top).clamp(2, 110).toDouble(),
          decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
        ),
      ]);
}

class _Key extends StatelessWidget {
  const _Key({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 13, color: C.ink2)),
      ]);
}
