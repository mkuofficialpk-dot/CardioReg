import 'package:flutter/material.dart';

import '../../data/filters.dart';
import '../../domain/domain.dart';
import '../record/record_screen.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show isPhone, toast;
import '../../widgets/kit.dart';
import '../../widgets/patient_card.dart';
import 'analysis_view.dart';
import 'explore_model.dart';
import 'filter_editor.dart';
import 'quality_view.dart';
import 'search_picker.dart';

/// Finds a group of patients with filters, and opens its analysis. Tablet: the filters stay on the left.
class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key, required this.person, required this.model});
  final Person person;
  final ExploreModel model;
  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  ExploreModel get model => widget.model;

  /// Shown first in the list of fields.
  static const _often = ['procedure_category', Derived.year, 'urgency', 'sex', Derived.ageGroup, 'surgeon', Derived.died];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => model.load());
  }

  // ------------------------------------------------------------------ steps

  Future<void> _addFilter() async {
    final key = await pickFromList<String>(context,
        title: 'Add a filter', hint: 'Any field, for example creatinine', sections: fieldSections(filterableKeys(), first: _often));
    if (key != null && mounted) await editFilter(context, model, key.single);
  }

  void _change(Query next, String message) {
    final before = model.query;
    model.setQuery(next);
    toast(context, message, action: 'Undo', onAction: () => model.setQuery(before));
  }

  Future<void> _save() async {
    final name = await showDialog<String>(context: context, builder: (_) => const _GroupName());
    if (name == null) return;
    final ok = await model.saveGroup(name);
    if (mounted) toast(context, ok ? '“$name” saved.' : 'The group could not be saved. Try again.');
  }

  Future<void> _delete(SavedGroup g) async {
    final yes = await kitConfirm(context,
        title: 'Delete “${g.name}”?', text: 'Only the saved filters are deleted. No patient changes.', yes: 'Delete group', no: 'Keep it', danger: true);
    if (!yes) return;
    final ok = await model.deleteGroup(g);
    if (!ok && mounted) toast(context, 'The group could not be deleted. Try again.');
  }

  Future<void> _open(CaseRecord r) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecordScreen(record: r, person: widget.person)));
    await model.load();
  }

  /// A page of its own on a phone; the right side on a tablet.
  void _show(ExploreView v) {
    if (!isPhone(context)) return model.show(v);
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (c) => KitTheme(
        child: Scaffold(
          backgroundColor: C.bg,
          body: SafeArea(
            bottom: false,
            child: v == ExploreView.quality
                ? QualityView(model: model, person: widget.person, onBack: () => Navigator.pop(c))
                : AnalysisView(model: model, person: widget.person, onBack: () => Navigator.pop(c)),
          ),
        ),
      ),
    ));
  }

  // ------------------------------------------------------------------ building

  @override
  Widget build(BuildContext context) => KitTheme(
        child: ListenableBuilder(
          listenable: model,
          builder: (context, _) {
            if (!model.loaded) return model.failed ? _failed() : const Center(child: CircularProgressIndicator());
            if (model.all.isEmpty) return _nobody();
            return isPhone(context) ? _phone() : _tablet();
          },
        ),
      );

  Widget _failed() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 14, children: [
          const Text('The patients could not be read. Nothing is lost.', style: TextStyle(fontSize: 15.5, color: C.ink2)),
          SoftButton(label: 'Try again', small: true, onPressed: model.load),
        ]),
      );

  Widget _nobody() => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
            Text('Nothing to explore yet', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            Text('Add patients first. Then you can find groups here, compare them and see their results.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 15.5, color: C.ink3, height: 1.5)),
          ]),
        ),
      );

  Widget _phone() {
    final m = model.matches, filters = !model.query.isEmpty;
    final under = MediaQuery.paddingOf(context).bottom;
    return Stack(children: [
      CustomScrollView(key: const PageStorageKey('explore'), slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          sliver: SliverList.list(children: [
            _title(),
            ..._group(),
            if (!filters) ...[..._start(), ..._saved(), ..._checks()],
          ]),
        ),
        if (filters) ...[
          if (m.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              sliver: KitSliverGroup(count: m.length, row: (_, i) => PatientCard(m[i], onTap: () => _open(m[i]))),
            ),
          SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16), sliver: SliverList.list(children: [if (m.isEmpty) _noMatch(), ..._saved(), ..._checks()])),
        ],
        SliverToBoxAdapter(child: SizedBox(height: under + 96)),
      ]),
      if (m.isNotEmpty)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: Padding(padding: EdgeInsets.only(bottom: under), child: BottomActions(children: [_analyse()])),
          ),
        ),
    ]);
  }

  Widget _tablet() {
    final m = model.matches;
    return PopScope(
      canPop: model.view == ExploreView.patients,
      onPopInvokedWithResult: (popped, _) => popped ? null : model.show(ExploreView.patients),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 372,
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 16, 12, 28), children: [_title(), ..._group(), if (model.query.isEmpty) ..._start(), ..._saved()]),
        ),
        Expanded(
          child: switch (model.view) {
            ExploreView.analysis => AnalysisView(model: model, person: widget.person, onBack: () => model.show(ExploreView.patients)),
            ExploreView.quality => QualityView(model: model, person: widget.person, onBack: () => model.show(ExploreView.patients)),
            ExploreView.patients => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 14, 20, 0),
                  child: Row(children: [
                    const Expanded(child: KitHeading('Patients in this group')),
                    TextButton(onPressed: () => _show(ExploreView.quality), child: Text(model.issues.isEmpty ? 'Data quality' : 'Data quality, ${model.issues.length} to fix')),
                  ]),
                ),
                Expanded(
                  child: m.isEmpty
                      ? _noMatch()
                      : CustomScrollView(slivers: [
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(28, 0, 28, listEnd),
                            sliver: KitSliverGroup(count: m.length, row: (_, i) => PatientCard(m[i], onTap: () => _open(m[i]))),
                          ),
                        ]),
                ),
                if (m.isNotEmpty) BottomActions(children: [_analyse()]),
              ]),
          },
        ),
      ]),
    );
  }

  Widget _analyse() {
    final n = model.matches.length;
    return FilledButton(onPressed: () => _show(ExploreView.analysis), child: Text('Analyse $n ${n == 1 ? 'patient' : 'patients'}'));
  }

  Widget _title() => Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Semantics(
              header: true,
              child: const Text('Explore', style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800, letterSpacing: -.8, height: 1.4, color: C.ink))),
          if (!model.query.isEmpty) SoftButton(label: 'Clear', small: true, onPressed: () => _change(const Query(), 'Filters cleared.')),
        ]),
      );

  /// How many patients, and the filters that find them.
  List<Widget> _group() {
    final q = model.query, n = model.matches.length;
    return [
      if (model.showTip) _Tip(onDone: model.tipDone),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 0, 8),
        child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Semantics(
            liveRegion: true,
            child: Text.rich(
              TextSpan(text: '$n', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -1, color: C.ink), children: [
                TextSpan(
                    text: '  of ${model.all.length} patients',
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w400, letterSpacing: 0, color: C.ink3)),
              ]),
              style: const TextStyle(fontFeatures: tabular),
            ),
          ),
          if (!q.isEmpty && model.openGroup == null) TextButton(onPressed: _save, child: const Text('Save group')),
        ]),
      ),
      if (q.isEmpty)
        SoftButton(label: 'Add filter', icon: Icons.add, onPressed: _addFilter)
      else
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in q.conds)
            _FilterPill(
              c.describe(),
              onTap: () => editFilter(context, model, c.key),
              onRemove: () => _change(q.without(q.conds.indexOf(c)), 'Filter removed.'),
            ),
          _AddPill(onTap: _addFilter),
        ]),
      if (q.conds.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: KitSegments<bool>(
              label: 'How the filters work together',
              choices: const {false: 'Match all', true: 'Match any'},
              value: q.any,
              onChanged: (any) => model.setQuery(q.withAny(any))),
        ),
      for (final note in model.leftOut) KitNote(Icons.info_outline, note),
    ];
  }

  List<Widget> _start() => [
        const KitHeading('Quick filters'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (name, q) in ExploreModel.quick(DateTime.now())) KitPill(name, on: false, onTap: () => model.setQuery(q)),
        ]),
      ];

  List<Widget> _saved() => [
        if (model.groups.isNotEmpty) ...[
          const KitHeading('Saved groups'),
          KitGroup(children: [
            for (final g in model.groups)
              () {
                final n = model.sizeOf(g), open = model.openGroup?.id == g.id;
                return KitRow(
                  leading: Icon(open ? Icons.bookmark : Icons.bookmark_outline, color: open ? C.tonalInk : C.ink3),
                  title: g.name,
                  detail: '$n ${n == 1 ? 'patient' : 'patients'}',
                  selected: open,
                  trailing: PopupMenuButton<String>(
                    tooltip: 'More for ${g.name}',
                    onSelected: (_) => _delete(g),
                    itemBuilder: (_) => [menuItem('delete', Icons.delete_outline, 'Delete group', danger: true)],
                  ),
                  onTap: () => model.setQuery(g.query),
                );
              }(),
          ]),
        ],
      ];

  List<Widget> _checks() {
    final n = model.issues.length;
    return [
      const KitHeading('Checks'),
      KitGroup(children: [
        KitRow(
          leading: const Icon(Icons.fact_check_outlined, color: C.ink3),
          title: 'Data quality',
          detail: n == 0 ? 'Nothing to fix' : '$n ${n == 1 ? 'thing' : 'things'} to fix',
          trailing: rowArrow,
          onTap: () => _show(ExploreView.quality),
        ),
      ]),
    ];
  }

  Widget _noMatch() => const Padding(
        padding: EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Column(spacing: 6, children: [
          Text('No patients match', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          Text('Remove a filter, or change one.', style: TextStyle(fontSize: 15, color: C.ink3)),
        ]),
      );
}

/// A filter in use. Tap the words to change it, the cross to remove it.
class _FilterPill extends StatelessWidget {
  const _FilterPill(this.text, {required this.onTap, required this.onRemove});
  final String text;
  final VoidCallback onTap, onRemove;
  @override
  Widget build(BuildContext context) => Material(
        color: C.ink,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(17, 8, 2, 8),
                    child: Align(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Text(text, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Colors.white))),
                  ),
                ),
              ),
            ),
          ),
          IconButton(onPressed: onRemove, icon: const Icon(Icons.close, size: 19), color: Colors.white, tooltip: 'Remove $text'),
        ]),
      );
}

class _AddPill extends StatelessWidget {
  const _AddPill({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Material(
          color: C.surface,
          shape: const StadiumBorder(side: BorderSide(color: C.borderStrong)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: const Padding(
              padding: EdgeInsets.fromLTRB(13, 12, 17, 12),
              child: Row(mainAxisSize: MainAxisSize.min, spacing: 7, children: [
                Icon(Icons.add, size: 20, color: C.ink2),
                Text('Add filter', style: TextStyle(fontSize: 14.5, color: C.ink2)),
              ]),
            ),
          ),
        ),
      );
}

class _Tip extends StatelessWidget {
  const _Tip({required this.onDone});
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: KitGroup(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('How Explore works', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              const Text('Add filters until you have the group you want. Then tap Analyse for its tables, comparisons and results. Share them as a PDF or for Excel.',
                  style: TextStyle(fontSize: 14.5, color: C.ink3, height: 1.5)),
              Align(alignment: Alignment.centerRight, child: TextButton(onPressed: onDone, child: const Text('Got it'))),
            ]),
          ),
        ]),
      );
}

class _GroupName extends StatefulWidget {
  const _GroupName();
  @override
  State<_GroupName> createState() => _GroupNameState();
}

class _GroupNameState extends State<_GroupName> {
  final name = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KitTheme(
        child: AlertDialog(
          title: const Text('Save this group', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 400,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('New patients who match join it by themselves.', style: TextStyle(fontSize: 15, color: C.ink3, height: 1.45)),
                const SizedBox(height: 16),
                KitField(
                    label: 'Name',
                    controller: name,
                    hint: 'For example Diabetic CABG, low EF',
                    capitals: TextCapitalization.sentences,
                    autofocus: true,
                    onChanged: (_) => setState(() {})),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(onPressed: name.text.trim().isEmpty ? null : () => Navigator.pop(context, name.text.trim()), child: const Text('Save')),
          ],
        ),
      );
}
