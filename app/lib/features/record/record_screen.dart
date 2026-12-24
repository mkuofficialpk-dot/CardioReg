import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../capture/handoff.dart';
import '../../capture/model/case_facts.dart';
import '../../capture/ui/capture_entry.dart';
import '../../capture/ui/pending_note.dart';
import '../../data/icu.dart' show icuFilledKeys;
import '../../domain/domain.dart';
import '../../fields.dart';
import '../../screens/scan.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show toast;
import '../../widgets/kit.dart';
import '../case_summary/case_summary_model.dart';
import '../case_summary/case_summary_screen.dart';
import '../icu/icu_view.dart';
import '../import_review/import_screen.dart';
import '../syntax/syntax_model.dart';
import '../syntax/syntax_screen.dart';
import 'record_fields.dart';
import 'record_lists.dart';
import 'record_model.dart';
import 'record_overview.dart';
import 'section_layout.dart';

/// One patient's operation. On a phone the list of sections comes first and each section is a page; on a tablet they
/// stand side by side. Closes with the record when it was deleted.
class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key, required this.record, required this.person, this.startSection});
  final CaseRecord record;
  final Person person;

  /// Opened for this section only: on a phone, back leads straight out again.
  final String? startSection;
  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> with UsesServices {
  static const _sideBySide = 900.0;

  late final RecordModel model;
  ScaffoldMessengerState? _messenger;

  /// The open section. Null: the list of sections, on a phone.
  late String? _open = widget.startSection;
  late bool _straightOut = widget.startSection != null;
  Set<String> _fromIcu = {};
  int _captured = 0;

  String _conduit = 'SVG';
  final _targets = <String>{};

  @override
  void initState() {
    super.initState();
    model = RecordModel(widget.record, widget.person, app.patients, onLost: (name) => _messenger?.showSnackBar(SnackBar(
        duration: const Duration(seconds: 12), content: Text('The last change to $name could not be saved. Open the record and enter it again.'))));
    _fromIcu = icuFilledKeys(model.data);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  /// Which values came from the ICU record is fixed while a section is open, so no box moves away under the finger.
  void _go(String? id) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _open = id;
      _straightOut = false;
      _fromIcu = icuFilledKeys(model.data);
      _targets.clear();
    });
  }

  // ------------------------------------------------------------------ other screens

  Future<void> _summary() async {
    await model.flush();
    if (!mounted) return;
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => CaseSummaryScreen(model: CaseSummaryModel(model.record.copy(), widget.person, app.audit))));
  }

  Future<void> _syntax() => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => SyntaxScreen(
          model: SyntaxModel(record: model.record),
          onSave: (r) => model.setAll({
            'syntax': r.lesions,
            'syntax_diffuse': r.diffuse == 0 ? null : r.diffuse,
            'dominance': r.leftDominant ? 'Left' : 'Right',
            'syntax_score': r.score == r.score.roundToDouble() ? r.score.toInt() : r.score,
          }),
        ),
      ));

  Future<void> _import({bool scan = false}) async {
    await model.flush();
    if (!mounted) return;
    final saved = scan
        ? await scanForm(context, widget.person, target: model.record)
        : await Navigator.of(context)
            .push<CaseRecord>(MaterialPageRoute(builder: (_) => ImportScreen(person: widget.person, target: model.record)));
    if (saved == null || !mounted) return;
    model.replace(saved);
    toast(context, 'The new values are amber. Check each one with the file and confirm it.');
  }

  /// Photos and PDFs of the patient's file, read section by section.
  Future<void> _capture() async {
    await model.flush();
    if (!mounted) return;
    final r = model.record;
    await CaptureEntry.open(context, caseId: r.id, patientLabel: r.name.isNotEmpty ? r.name : 'MR ${r.mrn}', facts: CaseFacts.of(r.data), onReview: _review);
    if (mounted) setState(() => _captured++);
  }

  Future<bool> _review(CaptureHandoff h) async {
    final saved = await Navigator.of(context).push<CaseRecord>(MaterialPageRoute(
      builder: (_) => ImportScreen(
        person: widget.person,
        target: model.record,
        preparsed: h.result,
        sources: h.sources,
        confirmedKeys: h.confirmed,
        intro: h.intro,
        sourceLabel: 'the file',
      ),
    ));
    if (saved == null || !mounted) return false;
    model.replace(saved);
    return true;
  }

  Future<void> _delete() async {
    final yes = await kitConfirm(context,
        title: 'Delete this record?',
        text: 'It leaves the patient list. You can undo straight after, and a consultant can bring it back from Settings, Recently deleted.',
        yes: 'Delete record',
        danger: true);
    if (!yes || !mounted) return;
    try {
      await model.delete();
    } catch (_) {
      if (mounted) toast(context, 'The record could not be deleted.');
      return;
    }
    if (mounted) Navigator.of(context).pop(model.record);
  }

  Future<void> _scores() async {
    final to = await showScores(context, model);
    if (to == null || !mounted) return;
    to == 'syntax' ? await _syntax() : _go(to);
  }

  // ------------------------------------------------------------------ the screen

  String get _name => model.record.name.isEmpty ? 'New patient' : model.record.name;

  String get _who {
    final d = model.data, r = model.record;
    final sex = '${d['sex'] ?? ''}';
    return [
      'MR ${r.mrn}',
      [if (filled(d['age'])) '${d['age']}', if (sex.isNotEmpty) sex[0]].join(' '),
      r.procedure,
    ].where((e) => e.isNotEmpty).join(' · ');
  }

  String get _saved => switch (model.save) {
        SaveState.pending || SaveState.saving => 'Saving…',
        SaveState.failed => 'Not saved',
        _ => 'Saved',
      };

  Widget get _undo => IconButton(onPressed: model.canUndo ? model.undo : null, icon: const Icon(Icons.undo), tooltip: 'Undo');

  Widget get _menu => PopupMenuButton<String>(
        tooltip: 'More',
        icon: const Icon(Icons.more_vert),
        onSelected: (v) => switch (v) {
          'summary' => _summary(),
          'syntax' => _syntax(),
          'capture' => _capture(),
          'scan' => _import(scan: true),
          'import' => _import(),
          _ => _delete(),
        },
        itemBuilder: (_) => [
          menuItem('summary', Icons.picture_as_pdf_outlined, 'Case summary'),
          menuItem('syntax', Icons.calculate_outlined, 'SYNTAX calculator'),
          menuItem('capture', Icons.add_a_photo_outlined, 'Add the patient’s file'),
          menuItem('scan', Icons.document_scanner_outlined, 'Scan a printed form'),
          menuItem('import', Icons.content_paste_go_outlined, 'Import from Claude'),
          if (widget.person.canDelete) menuItem('delete', Icons.delete_outline, 'Delete record', danger: true),
        ],
      );

  @override
  Widget build(BuildContext context) => KitTheme(
        child: LayoutBuilder(
          builder: (context, box) => ListenableBuilder(
            listenable: model,
            builder: (context, _) {
              final wide = box.maxWidth >= _sideBySide;
              return PopScope(
                canPop: wide || _open == null || _straightOut,
                onPopInvokedWithResult: (left, _) {
                  if (!left) _go(null);
                },
                child: Scaffold(
                  backgroundColor: C.bg,
                  body: SafeArea(bottom: false, child: wide ? _both() : (_section == null ? _overview() : _page(_section!, wide: false))),
                ),
              );
            },
          ),
        ),
      );

  /// Another procedure can take the open section away.
  SectionDef? get _section => _open == null ? null : model.sections.where((s) => s.id == _open).firstOrNull;

  Widget _both() => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 344,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            KitBar(title: _name, subtitle: _who, onBack: () => Navigator.maybePop(context), action: _menu),
            Expanded(
              child: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + MediaQuery.paddingOf(context).bottom), children: [
                SectionList(model: model, open: (_section ?? _first).id, slim: true, onOpen: (s) => _go(s.id)),
              ]),
            ),
          ]),
        ),
        const VerticalDivider(width: 1, color: C.border),
        Expanded(child: _page(_section ?? _first, wide: true)),
      ]);

  /// What the tablet shows before a section is chosen. Fixed, so that filling it in does not turn the page.
  late final SectionDef _first = model.next ?? model.sections.first;

  Widget _overview() {
    final n = model.toCheckCount, next = model.next;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitBar(title: _name, subtitle: _who, onBack: () => Navigator.maybePop(context), action: Row(mainAxisSize: MainAxisSize.min, children: [_undo, _menu])),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, listEnd), children: [
          _notSaved(),
          CapturePendingNote(caseId: model.record.id, onContinue: _capture, version: _captured),
          ScoreStats(model: model, onTap: _scores),
          const SizedBox(height: 14),
          SectionList(model: model, onOpen: (s) => _go(s.id)),
        ]),
      ),
      BottomActions(children: [
        next == null
            ? FilledButton(onPressed: _summary, child: const Text('Case summary'))
            : FilledButton(
                onPressed: () => _go(next.id),
                child: Text(n == 0 ? 'Continue: ${shortTitle(next)}' : (n == 1 ? 'Check 1 value' : 'Check $n values'),
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
      ]),
    ]);
  }

  /// Stays until it worked: this is the one thing nobody may miss.
  Widget _notSaved() => model.save != SaveState.failed
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Semantics(
            liveRegion: true,
            child: KitCaution(
              danger: true,
              title: 'The last change is not saved',
              text: 'It is still here. Try again before you leave this record.',
              action: SoftButton(label: 'Try again', small: true, onPressed: model.flush),
            ),
          ),
        );

  Widget _page(SectionDef s, {required bool wide}) {
    if (s.id == 'icu') {
      return IcuView(
        model: model.icu,
        subtitle: wide ? _saved : '$_name · $_saved',
        onBack: wide ? null : () => Navigator.maybePop(context),
        onUndo: model.canUndo ? model.undo : null,
        onRead: _capture,
      );
    }
    final p = model.progress(s);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      wide
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: KitBar(title: s.title, subtitle: '${progressWords(s, p)} · $_saved', action: _undo))
          : KitBar(title: _name, subtitle: _saved, onBack: () => Navigator.maybePop(context), action: Row(mainAxisSize: MainAxisSize.min, children: [_undo, _menu])),
      Expanded(
        child: LayoutBuilder(builder: (context, box) {
          final side = wide ? 28.0 : 16.0;
          return SingleChildScrollView(
            key: ValueKey(s.id),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(side, 4, side, listEnd),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _notSaved(),
              if (wide) ...[
                CapturePendingNote(caseId: model.record.id, onContinue: _capture, version: _captured),
                ScoreStats(model: model, onTap: _scores),
              ] else
                SectionSwitcher(model: model, section: s, onOpen: (to) => _go(to.id)),
              ..._groups(s),
            ]),
          );
        }),
      ),
      BottomActions(children: _actions(s, p)),
    ]);
  }

  List<Widget> _groups(SectionDef s) => [
        for (final (title, fields) in groupsOf(s, first: _fromIcu, firstTitle: 'Worked out from the ICU record'))
          if (fields.first.k == 'graft_list')
            GraftsView(
              model: model,
              conduit: _conduit,
              targets: _targets,
              onConduit: (c) => setState(() => _conduit = c),
              onTarget: (t) => setState(() => _targets.contains(t) ? _targets.remove(t) : _targets.add(t)),
            )
          else if (fields.first.k == 'inr_log')
            InrView(model: model)
          else ...[
            if (title.isEmpty) const SizedBox(height: 14) else KitHeading(title),
            FieldGroupCard(model: model, fields: fields, fromIcu: _fromIcu),
          ],
      ];

  /// What to do now comes first; going on is always possible.
  List<Widget> _actions(SectionDef s, SectionProgress p) {
    final next = model.after(s);
    final words = next == null ? 'Done' : 'Next: ${shortTitle(next)}';
    void onNext() => next == null ? Navigator.maybePop(context) : _go(next.id);
    final (String, IconData?, VoidCallback)? now = p.toCheck > 0
        ? (p.toCheck == 1 ? 'I checked it, confirm' : 'I checked all ${p.toCheck}, confirm', null, () => _confirm(s))
        : _targets.isNotEmpty
            ? ('Add ${_targets.length == 1 ? '1 graft' : '${_targets.length} grafts'}', Icons.add, _addGrafts)
            : s.id == 'ac'
                ? ('Add INR reading', Icons.add, () => editRow(context, model, 'inr_log'))
                : null;
    if (now == null) return [FilledButton(onPressed: onNext, child: Text(words, maxLines: 1, overflow: TextOverflow.ellipsis))];
    final (label, icon, act) = now;
    return [
      icon == null
          ? FilledButton(onPressed: act, child: Text(label))
          : FilledButton.icon(onPressed: act, icon: Icon(icon), label: Text(label)),
      TextButton(onPressed: onNext, child: Text(words, maxLines: 1, overflow: TextOverflow.ellipsis)),
    ];
  }

  void _confirm(SectionDef s) {
    final keys = model.toCheck(s);
    model.confirm(keys);
    toast(context, keys.length == 1 ? 'Confirmed.' : 'All ${keys.length} confirmed.', action: 'Undo', onAction: model.undo);
  }

  void _addGrafts() {
    final n = _targets.length;
    model.set('graft_list', [
      ...rowsOf(model, 'graft_list'),
      for (final t in _targets) {'conduit': _conduit, 'target': t, 'config': 'Single'},
    ]);
    setState(_targets.clear);
    toast(context, n == 1 ? 'Graft added.' : '$n grafts added.', action: 'Undo', onAction: model.undo);
  }
}
