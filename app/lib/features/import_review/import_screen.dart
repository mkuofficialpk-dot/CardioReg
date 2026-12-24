import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/services.dart';
import '../../data/icu.dart';
import '../../data/import_parser.dart';
import '../../domain/domain.dart';
import '../../fields.dart';
import '../../screens/icu_panel.dart' show unitStrengths;
import '../../theme.dart';
import '../../widgets/common.dart' show fmtDate, toast;
import '../../widgets/kit.dart';
import 'import_model.dart';

/// The last check of values that came from the reader, the scanner or Claude, before they go into a record
/// (design v4 screen 40). Pops with the record that was written, or null.
class ImportScreen extends StatefulWidget {
  const ImportScreen(
      {super.key,
      required this.person,
      this.target,
      this.initialText,
      this.preparsed,
      this.sources,
      this.scanImages,
      this.sourceLabel = 'Claude',
      this.confirmedKeys,
      this.intro});
  final Person person;
  final CaseRecord? target; // importing into an open record
  final String? initialText; // shared or pasted text
  final ImportResult? preparsed; // from the scanner or the reader
  final Map<String, String>? sources; // where each value was found
  final List<String>? scanImages; // scanned pages, deleted when this screen closes
  final String sourceLabel;

  /// Values the doctor already confirmed in the reader.
  final Set<String>? confirmedKeys;

  /// A line at the top (the reader's summary).
  final String? intro;
  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> with UsesServices {
  late final model = ImportModel(
    app.patients,
    app.audit,
    widget.person,
    target: widget.target,
    confirmedKeys: widget.confirmedKeys ?? const {},
    sourceLabel: widget.sourceLabel,
    strengths: unitStrengths,
  );
  final _pasted = TextEditingController();
  bool _keepFew = false;

  List<String> get _photos => widget.scanImages ?? const [];

  /// "File: 1.4", "Claude: 1.4".
  String get _source {
    final word = widget.sourceLabel.replaceFirst('the ', '');
    return word[0].toUpperCase() + word.substring(1);
  }

  @override
  void initState() {
    super.initState();
    if (widget.preparsed != null) {
      model.use(widget.preparsed!);
    } else if (widget.initialText != null) {
      model.readText(widget.initialText!);
    } else {
      _paste(auto: true);
    }
  }

  @override
  void dispose() {
    // Photos are never kept.
    for (final p in _photos) {
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
    _pasted.dispose();
    model.dispose();
    super.dispose();
  }

  /// [auto]: when the screen opens, only something that looks like a reply is taken.
  Future<void> _paste({bool auto = false}) async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (!mounted) return;
    if (auto) {
      if (text.contains('{') && text.contains('}')) model.readText(text);
    } else if (text.isEmpty) {
      model.fail('The clipboard is empty. In Claude, tap Copy under the reply first.');
    } else {
      model.readText(text);
    }
  }

  Future<void> _useClaude() async {
    final record = await Navigator.of(context)
        .push<CaseRecord>(MaterialPageRoute(builder: (_) => ImportScreen(person: widget.person, target: widget.target)));
    if (record != null && mounted) Navigator.of(context).pop(record);
  }

  Future<void> _apply() async {
    final record = await model.apply();
    if (!mounted) return;
    if (record != null) {
      Navigator.of(context).pop(record);
    } else {
      toast(context, 'The values could not be saved. Nothing was changed; try again.');
    }
  }

  @override
  Widget build(BuildContext context) => KitTheme(
        child: Scaffold(
          backgroundColor: C.bg,
          body: SafeArea(
            bottom: false,
            child: ListenableBuilder(
              listenable: model,
              builder: (context, _) {
                final paste = model.result == null;
                final into = widget.target;
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  KitBar(
                    title: paste ? 'Import from Claude' : 'Check values',
                    subtitle: into == null ? null : 'Into: ${[into.mrn, into.name].where(filled).join(', ')}',
                    cross: true,
                    onBack: () => Navigator.pop(context),
                  ),
                  Expanded(child: paste ? KitBody(children: _pasteStep()) : _review()),
                  paste
                      ? BottomActions(centered: true, children: [
                          FilledButton.icon(onPressed: _paste, icon: const Icon(Icons.content_paste, size: 20), label: const Text('Paste from clipboard')),
                        ])
                      : _bottom(),
                ]);
              },
            ),
          ),
        ),
      );

  // ------------------------------------------------------------------ paste

  List<Widget> _pasteStep() => [
        const KitHeading('For handwritten files'),
        const KitGroup(children: [
          _Step('1', 'In the Claude app, open your CardioReg Reader project and add photos of the file. Cover the patient’s name first if you can.'),
          _Step('2', 'When Claude replies, tap Copy under the reply, or Share and choose CardioReg.'),
          _Step('3', 'Come back here and tap Paste. You will check every value before it is saved.'),
        ]),
        if (model.error != null) KitFieldError(model.error!),
        const SizedBox(height: 20),
        KitField(label: 'Or paste it here', controller: _pasted, hint: '{ "mrn": "…", … }', minLines: 4, maxLines: 10),
        const SizedBox(height: 10),
        Align(alignment: Alignment.centerRight, child: SoftButton(small: true, label: 'Read', onPressed: () => model.readText(_pasted.text))),
        const KitNote(Icons.info_outline, 'First time? Settings, Claude Reader has the one-time setup.'),
      ];

  // ------------------------------------------------------------------ review

  Widget _review() => LayoutBuilder(builder: (context, box) {
        final side = ((box.maxWidth - 720) / 2).clamp(16.0, double.infinity);
        final shown = model.of(model.tab);
        return CustomScrollView(slivers: [
          SliverPadding(padding: EdgeInsets.symmetric(horizontal: side), sliver: SliverList.list(children: _top())),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 14, side, listEnd),
            sliver: shown.isEmpty
                ? const SliverToBoxAdapter(
                    child: Padding(padding: EdgeInsets.all(20), child: Text('Nothing here.', style: TextStyle(color: C.ink3, fontSize: 15))))
                : model.tab == Difference.different
                    ? SliverList.separated(
                        itemCount: shown.length, separatorBuilder: (_, __) => const SizedBox(height: 12), itemBuilder: (_, i) => _different(shown[i].key))
                    : KitSliverGroup(count: shown.length, row: (_, i) => _value(shown[i])),
          ),
        ]);
      });

  List<Widget> _top() {
    final r = model.result!;
    final confirmed = model.rows.where((e) => model.isConfirmed(e.key)).length;
    final known = model.known, mr = model.mrn;
    final few = widget.scanImages != null && r.values.length < 6 && !_keepFew;
    return [
      if (widget.intro != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(widget.intro!, style: const TextStyle(fontSize: 15, color: C.ink2, height: 1.45)),
        ),
      if (confirmed > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
          child: Wrap(spacing: 16, runSpacing: 6, children: [
            KitStatus('$confirmed confirmed in a section', color: C.greenInk),
            if (model.rows.length > confirmed) KitStatus('${model.rows.length - confirmed} still to check', color: C.amberInk),
          ]),
        ),
      if (model.wrongPatient)
        KitCaution(
          danger: true,
          title: 'MR number does not match',
          text: 'The file says $mr; this record is ${widget.target!.mrn}. Is this the right patient?',
          action: Wrap(spacing: 10, runSpacing: 8, children: [
            SoftButton(small: true, label: 'No, cancel', onPressed: () => Navigator.pop(context)),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: C.red, minimumSize: const Size(64, 40), padding: const EdgeInsets.symmetric(horizontal: 18)),
              onPressed: model.confirmPatient,
              child: const Text('Yes, same patient'),
            ),
          ]),
        ),
      if (widget.target == null)
        if (known != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
            child: Text(
                '${_number(mr)} is already in CardioReg: ${[
                  known.name.isEmpty ? 'no name' : known.name,
                  known.procedure,
                  if (known.surgeryDate.isNotEmpty) 'on ${fmtDate(known.surgeryDate)}',
                ].where(filled).join(', ')}. Where should these values go?',
                style: const TextStyle(fontSize: 15, color: C.ink, height: 1.45)),
          ),
          KitChoices(
            choices: const {false: 'Into that record', true: 'A new operation'},
            value: model.newOperation,
            onChanged: (v) => model.putInto(newOperation: v),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: mr.isEmpty
                ? const KitStatus('No MR number found', color: C.amberInk, more: 'a new patient is made, add the number in the record')
                : KitStatus('New patient', color: C.greenInk, more: '${_number(mr)} is not on this tablet yet'),
          ),
      if (few)
        KitCaution(
          title: 'Only ${r.values.length} ${r.values.length == 1 ? 'value' : 'values'} found',
          text: 'If this page is handwritten, Import from Claude usually reads far more: history, grafts and valve details too.',
          action: Wrap(spacing: 10, runSpacing: 8, children: [
            SoftButton(small: true, label: 'Use Import from Claude', onPressed: _useClaude),
            TextButton(onPressed: () => setState(() => _keepFew = true), child: const Text('Keep these')),
          ]),
        ),
      if (r.problems.isNotEmpty || r.notes != null)
        KitCaution(text: [if (r.notes != null) 'Note from ${widget.sourceLabel}: ${r.notes}', ...r.problems].join('\n')),
      if (_photos.isNotEmpty) ..._scanned(),
      if (model.icu != null) ..._icu(),
      const SizedBox(height: 22),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Semantics(
          header: true,
          child: Text('${model.rows.length} ${model.rows.length == 1 ? 'value' : 'values'}',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: C.ink)),
        ),
      ),
      const SizedBox(height: 12),
      KitSegments(
        label: 'Which values',
        choices: {
          for (final (kind, word) in const [(Difference.different, 'Different'), (Difference.fresh, 'New'), (Difference.same, 'Same')])
            kind: '$word, ${model.of(kind).length}',
        },
        value: model.tab,
        onChanged: model.show,
      ),
    ];
  }

  List<Widget> _scanned() => [
        const KitHeading('Scanned pages, tap to zoom and compare'),
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _photos.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) => Semantics(
              button: true,
              label: 'Page ${i + 1}, open full screen',
              child: Material(
                color: C.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: C.border)),
                clipBehavior: Clip.antiAlias,
                child: Ink.image(
                  image: ResizeImage(FileImage(File(_photos[i])), width: 288),
                  width: 96,
                  fit: BoxFit.cover,
                  child: InkWell(onTap: () => _zoom(i)),
                ),
              ),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text('The photos are deleted when you leave this screen.', style: TextStyle(fontSize: 13.5, color: C.ink4)),
        ),
      ];

  void _zoom(int i) => showDialog<void>(
        context: context,
        builder: (c) => Dialog.fullscreen(
          backgroundColor: const Color(0xFF1B2232),
          child: SafeArea(
            child: Column(children: [
              Row(children: [
                IconButton(tooltip: 'Close', color: Colors.white, onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close)),
                Text('Page ${i + 1} of ${_photos.length}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
              ]),
              Expanded(child: InteractiveViewer(maxScale: 6, child: Center(child: Image.file(File(_photos[i]))))),
            ]),
          ),
        ),
      );

  List<Widget> _icu() {
    final icu = model.icu!, preview = model.icuPreview!;
    final arrival = parseT(icu['arrival']) == null ? null : '${icu['arrival']}';
    return [
      const SizedBox(height: 18),
      KitGroup(children: [
        KitRow(
          title: 'ICU flow sheet',
          detail: [
            '${describeIcu(icu)}${arrival == null ? '' : ', arrival ${fmtDate(arrival.substring(0, 10))} ${arrival.substring(11)}'}.',
            icuHasUnchecked({'_icu': icu})
                ? 'Rows still to check are amber in the ICU stay; compare each hour with the sheet there.'
                : 'Every row is checked.',
            if (preview.keptChecked > 0) '${preview.keptChecked} rows you already checked are kept as they are.',
          ].join('\n'),
        ),
      ]),
      if (preview.arrivalConflict != null) KitCaution(text: preview.arrivalConflict!),
    ];
  }

  static String _text(Object? v) {
    if (v is List) return v.whereType<Map>().map((m) => m.values.join(' ')).join(', ');
    final s = v?.toString() ?? '';
    return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s) ? fmtDate(s) : s;
  }

  /// Many numbers already begin with MR.
  static String _number(String mr) => mr.toUpperCase().startsWith('MR') ? mr : 'MR $mr';

  String? _found(String key) => widget.sources?[key] == null ? null : 'Found: ${widget.sources![key]}';

  Widget? _status(String key) => model.isConfirmed(key)
      ? const DotWord('Confirmed', C.greenInk)
      : model.result!.uncertain.contains(key)
          ? const DotWord('Unsure', C.red)
          : const DotWord('To check', C.amberInk);

  /// A new or unchanged value.
  Widget _value(ImportRow r) {
    final text = _text(model.result!.values[r.key]);
    final long = text.length > 32;
    return ValueRow(
      title: Fields.byKey[r.key]!.label,
      sub: _found(r.key),
      value: long ? null : text,
      quote: long ? text : null,
      status: r.kind == Difference.same && !model.isConfirmed(r.key) ? null : _status(r.key),
    );
  }

  /// The record has another value: one of the two is chosen.
  Widget _different(String key) {
    final found = _found(key), pick = model.choices[key];
    Widget option(bool fromFile, String text) {
      final on = pick == fromFile;
      // The file's value is amber, as it will be in the record until it is confirmed.
      final amber = fromFile && !model.isConfirmed(key);
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          inMutuallyExclusiveGroup: true,
          child: Material(
            color: !on ? C.surface : (amber ? const Color(0xFFFFFAEB) : const Color(0xFFEFF4FF)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: !on ? C.borderStrong : (amber ? const Color(0xFFF79009) : C.blue), width: on ? 2 : 1),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => model.choose(key, fromFile: fromFile),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    heightFactor: 1,
                    child: Text(text, style: TextStyle(fontSize: 15.5, color: C.ink, fontWeight: on ? FontWeight.w600 : FontWeight.w400)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: C.surface,
      borderRadius: BorderRadius.circular(18),
      elevation: .6,
      shadowColor: const Color(0x33101828),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(Fields.byKey[key]!.label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: C.ink))),
            const SizedBox(width: 12),
            _status(key)!,
          ]),
          if (found != null)
            Padding(padding: const EdgeInsets.only(top: 2), child: Text(found, style: const TextStyle(fontSize: 13.5, color: C.ink4, height: 1.4))),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [
              option(false, 'Record: ${_text(model.against?.data[key])}'),
              option(true, '$_source: ${_text(model.result!.values[key])}'),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _bottom() {
    final n = model.taken.length, wait = model.undecided;
    return BottomActions(
      centered: true,
      hint: model.wrongPatient
          ? 'Confirm the patient first.'
          : wait > 0
              ? 'Choose a value for $wait different ${wait == 1 ? 'field' : 'fields'}.'
              : model.confirmedKeys.isNotEmpty
                  ? 'Confirmed values keep their tick in the record. The rest stay “to check” until you confirm them there.'
                  : 'The values are marked “to check” in the record until you confirm them.',
      children: [
        FilledButton(
          onPressed: model.canApply ? _apply : null,
          child: Text(
            model.icuRows > 0
                ? (n == 0 ? 'Add ICU flow sheet' : 'Add $n ${n == 1 ? 'value' : 'values'} + ICU sheet')
                : n > 0
                    ? 'Add $n ${n == 1 ? 'value' : 'values'}'
                    : model.canApply
                        ? 'Confirm the same values'
                        : 'Nothing new to add',
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.number, this.text);
  final String number, text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
              radius: 15,
              backgroundColor: C.tonal,
              child: Text(number, style: const TextStyle(color: C.tonalInk, fontWeight: FontWeight.w700, fontSize: 14))),
          const SizedBox(width: 14),
          Expanded(child: Padding(padding: const EdgeInsets.only(top: 3), child: Text(text, style: const TextStyle(fontSize: 15, height: 1.45, color: C.ink2)))),
        ]),
      );
}
