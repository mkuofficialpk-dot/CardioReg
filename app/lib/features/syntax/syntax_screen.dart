import 'package:flutter/material.dart';

import '../../calc/syntax.dart';
import '../../theme.dart';
import '../../widgets/common.dart' show isPhone, toast;
import '../../widgets/kit.dart';
import 'lesion_view.dart';
import 'syntax_model.dart';

/// SYNTAX score by lesion. On its own tab it is a quick calculator; opened from a record, [onSave] puts the result
/// there.
class SyntaxScreen extends StatefulWidget {
  const SyntaxScreen({super.key, required this.model, this.onSave});
  final SyntaxModel model;
  final ValueChanged<SyntaxResult>? onSave;
  @override
  State<SyntaxScreen> createState() => _SyntaxScreenState();
}

class _SyntaxScreenState extends State<SyntaxScreen> {
  SyntaxModel get model => widget.model;
  bool get _inRecord => widget.onSave != null;

  @override
  void initState() {
    super.initState();
    // On a tablet the right side starts with the first lesion.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !isPhone(context) && model.open == null && model.lesions.isNotEmpty) model.openLesion(model.lesions.first);
    });
  }

  // ------------------------------------------------------------------ steps

  void _open([Lesion? l]) {
    l == null ? model.newLesion() : model.openLesion(l);
    if (!isPhone(context)) return;
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => LesionPage(model: model))).then((_) => model.close());
  }

  void _save() {
    widget.onSave!(model.result);
    Navigator.pop(context);
  }

  Future<void> _leave() async {
    final go = !model.changed ||
        await kitConfirm(context,
            title: 'Leave without saving?',
            text: 'The changes to the lesions are not in the record yet.',
            yes: 'Leave',
            no: 'Stay here',
            danger: true);
    if (go && mounted) Navigator.pop(context);
  }

  void _clear() {
    model.clear();
    toast(context, 'All lesions cleared.', action: 'Undo', onAction: model.undo);
  }

  // ------------------------------------------------------------------ building

  @override
  Widget build(BuildContext context) => KitTheme(
        child: ListenableBuilder(
          listenable: model,
          builder: (context, _) {
            final phone = isPhone(context);
            final body = phone ? _phone() : _tablet();
            if (!_inRecord) return body;
            return PopScope(
              canPop: !model.changed,
              onPopInvokedWithResult: (popped, _) => popped ? null : _leave(),
              child: Scaffold(backgroundColor: C.bg, body: SafeArea(bottom: false, child: body)),
            );
          },
        ),
      );

  Widget _phone() {
    final under = MediaQuery.paddingOf(context).bottom;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_inRecord) _bar(),
      Expanded(
        child: ListView(
            padding: EdgeInsets.fromLTRB(16, _inRecord ? 0 : 12, 16, _inRecord ? listEnd : under + 24), children: [if (!_inRecord) _title(), ..._overview()]),
      ),
      if (_inRecord) BottomActions(children: [_saveButton()]),
    ]);
  }

  Widget _tablet() => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: _inRecord ? 360 : 372,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_inRecord) _bar(),
            Expanded(
              child: ListView(
                  padding: EdgeInsets.fromLTRB(_inRecord ? 16 : 24, _inRecord ? 0 : 16, 12, 28), children: [if (!_inRecord) _title(), ..._overview()]),
            ),
          ]),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: model.open == null ? _nothingOpen() : LesionPane(model: model)),
            if (_inRecord) BottomActions(children: [_saveButton()]),
          ]),
        ),
      ]);

  Widget _saveButton() => FilledButton(onPressed: model.lesions.isEmpty ? null : _save, child: const Text('Save to record'));

  Widget _nothingOpen() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
            Text(model.lesions.isEmpty ? 'No lesions yet' : 'No lesion is open', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            Text(model.lesions.isEmpty ? 'Add the first one, then choose its segments here.' : 'Tap a lesion on the left to change it.',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 15.5, color: C.ink3, height: 1.5)),
          ]),
        ),
      );

  Widget _bar() {
    final r = model.record;
    return KitBar(
      title: 'SYNTAX score',
      subtitle: r == null ? null : [r.name.isEmpty ? 'No name' : r.name, if (r.mrn.isNotEmpty) 'MR ${r.mrn}'].join(' · '),
      onBack: () => Navigator.maybePop(context),
      action: _tools(),
    );
  }

  Widget _title() => Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(
                  header: true,
                  child: const Text('SYNTAX score', style: TextStyle(fontSize: 29, fontWeight: FontWeight.w800, letterSpacing: -.8, height: 1.4, color: C.ink))),
              const Text('Not linked to a patient', style: TextStyle(fontSize: 14, color: C.ink3)),
            ]),
          ),
          _tools(),
        ]),
      );

  Widget _tools() => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(onPressed: model.canUndo ? model.undo : null, icon: const Icon(Icons.undo), tooltip: 'Undo'),
        PopupMenuButton<int>(
          tooltip: 'More',
          icon: const Icon(Icons.more_vert),
          enabled: model.category != null,
          onSelected: (_) => _clear(),
          itemBuilder: (_) => const [PopupMenuItem(value: 0, child: Text('Clear all lesions'))],
        ),
      ]);

  /// The score and everything it is made of.
  List<Widget> _overview() => [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
          child: Semantics(
            liveRegion: true,
            child: Text.rich(
              TextSpan(text: points(model.total), style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w800, letterSpacing: -1, color: C.ink), children: [
                TextSpan(
                    text: '  ${model.category ?? 'No lesions yet'}',
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w400, letterSpacing: 0, color: C.ink3)),
              ]),
              style: const TextStyle(fontFeatures: tabular),
            ),
          ),
        ),
        const _Label('Dominance'),
        KitSegments<bool>(label: 'Dominance', choices: const {false: 'Right', true: 'Left'}, value: model.leftDominant, onChanged: model.setLeftDominant),
        const KitHeading('Lesions'),
        if (model.lesions.isNotEmpty)
          KitGroup(children: [
            for (final l in model.lesions)
              KitRow(
                title: [for (final id in l.segs) segmentById[id]?.name ?? id].join(', '),
                detail: _describe(l),
                value: points(model.scoreOf(l)),
                trailing: rowArrow,
                selected: identical(l, model.open) && !isPhone(context),
                onTap: () => _open(l),
              ),
          ]),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: _open, icon: const Icon(Icons.add, size: 22), label: const Text('New lesion')),
          ),
        ),
        const KitHeading('Diffusely diseased segments'),
        KitGroup(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: CountStepper(label: 'Diffusely diseased segments', value: model.diffuse, max: SyntaxModel.maxDiffuse, onChanged: model.setDiffuse),
            ),
          ),
        ]),
        if (_inRecord) const KitNote(Icons.info_outline, 'Saving writes the score, the dominance and every lesion to the record.'),
      ];

  static String _describe(Lesion l) {
    final parts = l.describe();
    return [parts.first, for (final p in parts.skip(1)) p[0].toLowerCase() + p.substring(1)].join(' · ');
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8), child: Text(text, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink3)));
}
