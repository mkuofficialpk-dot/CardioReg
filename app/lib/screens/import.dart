import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/icu.dart';
import '../data/import_parser.dart';
import '../domain/domain.dart';
import '../app/services.dart';
import '../fields.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'icu_panel.dart' show unitStrengths;

/// Review values that came from Claude/ChatGPT (or the scanner) before they go into a record.
/// Pops with the record that was written, or null.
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
  final ImportResult? preparsed; // from the scanner
  final Map<String, String>? sources; // where each scanned value was found
  final List<String>? scanImages; // scanned pages, deleted when this screen closes
  final String sourceLabel;

  /// Values the doctor already confirmed (in the capture module): they get a green tick and are added confirmed.
  final Set<String>? confirmedKeys;

  /// A line or two at the top (the capture module's summary).
  final String? intro;
  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

enum _Kind { diff, fresh, same }

class _ImportScreenState extends State<ImportScreen> with UsesServices {
  final paste = TextEditingController();
  ImportResult? result;
  String? error;
  CaseRecord? base; // record the values go into (null = new patient)
  List<CaseRecord> matches = [];
  String dest = 'existing'; // existing | newop (when the MR matches an existing patient)
  bool mrConfirmed = true;
  final picks = <String, bool>{}; // key → true = take imported value
  String tab = 'diff';
  bool busy = false;
  bool tipDismissed = false;

  /// Few values from a scan usually means handwriting: suggest Claude, never force it.
  bool get _weakScan => widget.scanImages != null && (result?.values.length ?? 0) < 6 && !tipDismissed;

  Future<void> _switchToClaude() async {
    final rec = await Navigator.of(context).push<CaseRecord>(
        MaterialPageRoute(builder: (_) => ImportScreen(person: widget.person, target: widget.target)));
    if (rec != null && mounted) Navigator.of(context).pop(rec);
  }

  @override
  void dispose() {
    // Photos are never kept.
    for (final p in widget.scanImages ?? const <String>[]) {
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
    paste.dispose();
    super.dispose();
  }

  void _viewPage(int i) {
    final imgs = widget.scanImages!;
    showDialog<void>(
      context: context,
      builder: (c) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(children: [
          Positioned.fill(child: InteractiveViewer(maxScale: 6, child: Center(child: Image.file(File(imgs[i]))))),
          Positioned(
            top: 12,
            right: 12,
            child: IconButton.filled(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(c),
              icon: const Icon(Icons.close),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.preparsed != null) {
      _use(widget.preparsed!);
    } else if (widget.initialText != null) {
      _read(widget.initialText!);
    } else {
      _tryClipboard(auto: true);
    }
  }

  Future<void> _tryClipboard({bool auto = false}) async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text ?? '';
    if (t.isEmpty) {
      if (!auto && mounted) setState(() => error = 'The clipboard is empty. In Claude, tap Copy under the reply first.');
      return;
    }
    if (auto && !(t.contains('{') && t.contains('}'))) return;
    _read(t);
  }

  void _read(String text) {
    try {
      _use(ImportParser.parse(text));
    } on ImportError catch (e) {
      setState(() => error = e.message);
    }
  }

  Future<void> _use(ImportResult r) async {
    CaseRecord? b = widget.target;
    var ok = true;
    var found = <CaseRecord>[];
    final mr = (r.values['mrn'] ?? '').toString().trim().toUpperCase();
    if (b != null) {
      if (mr.isNotEmpty && b.mrn.trim().toUpperCase() != mr && b.mrn.trim().isNotEmpty) ok = false;
    } else if (mr.isNotEmpty) {
      found = (await app.patients.byMrn(mr, widget.person)).records;
      if (found.isNotEmpty) b = found.first;
    }
    if (!mounted) return;
    setState(() {
      result = r;
      error = null;
      base = b;
      matches = found;
      mrConfirmed = ok;
      picks.clear();
      tab = _rows().any((e) => e.$2 == _Kind.diff) ? 'diff' : 'fresh';
    });
  }

  CaseRecord? get _against => widget.target ?? (dest == 'existing' ? base : null);

  bool _confirmed(String k) => widget.confirmedKeys?.contains(k) ?? false;

  /// (key, kind) for every imported value, in form order.
  List<(String, _Kind)> _rows() {
    final r = result;
    if (r == null) return [];
    final cur = _against?.data ?? const <String, Object?>{};
    final out = <(String, _Kind)>[];
    for (final f in Fields.byKey.values) {
      if (!r.values.containsKey(f.k)) continue;
      final a = cur[f.k], b = r.values[f.k];
      final kind = !filled(a)
          ? _Kind.fresh
          : jsonEncode(a) == jsonEncode(b) || '$a' == '$b'
              ? _Kind.same
              : _Kind.diff;
      out.add((f.k, kind));
    }
    return out;
  }

  String _show(Object? v) {
    if (v is List) return v.whereType<Map>().map((m) => m.values.join(' ')).join(' · ');
    final f = v?.toString() ?? '';
    return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(f) ? fmtDate(f) : f;
  }

  Future<void> _apply() async {
    final r = result!;
    final rows = _rows();
    setState(() => busy = true);
    final take = <String>[
      for (final (k, kind) in rows)
        if (kind == _Kind.fresh || (kind == _Kind.diff && picks[k] == true)) k,
    ];
    CaseRecord rec;
    final target = _against;
    if (target != null) {
      rec = target.copy();
      for (final k in take) {
        rec.data[k] = r.values[k];
        if (!_confirmed(k)) {
          rec.unverified.add(k);
        } else {
          rec.unverified.remove(k);
        }
      }
      if (r.icu != null) {
        rec.data['_icu'] = mergeIcu(icuOf(rec.data), r.icu!, await unitStrengths()).icu;
        if (icuHasUnchecked(rec.data)) rec.unverified.add('_icu');
      }
      await app.patients.save(rec, widget.person);
    } else {
      final data = <String, Object?>{
        'surgeon': widget.person.name,
        'entered_by': widget.person.name,
      };
      if (dest == 'newop' && base != null) {
        for (final k in patientKeys) {
          if (filled(base!.data[k])) data[k] = base!.data[k];
        }
      }
      for (final k in take) {
        data[k] = r.values[k];
      }
      if (r.icu != null) data['_icu'] = mergeIcu(null, r.icu!, await unitStrengths()).icu;
      rec = await app.patients.create(data, widget.person);
      rec.unverified.addAll(take.where((k) => !_confirmed(k)));
      if (icuHasUnchecked(rec.data)) rec.unverified.add('_icu');
      await app.patients.save(rec, widget.person);
    }
    await app.audit.add(widget.person, 'import', caseId: rec.id, detail: '${widget.sourceLabel}: ${take.length} values${r.icu == null ? '' : ' + ICU flow sheet (${describeIcu(r.icu!)})'}');
    if (mounted) Navigator.of(context).pop(rec);
  }

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Container(
            height: 76,
            padding: const EdgeInsets.only(left: 12, right: 20),
            decoration: const BoxDecoration(color: C.surface, border: Border(bottom: BorderSide(color: C.border))),
            child: Row(children: [
              IconButton(
                  tooltip: 'Cancel',
                  style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(widget.preparsed != null ? 'Review scanned values' : 'Import from ${widget.sourceLabel}',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
              ),
              if (widget.target != null && !phone)
                Text('Into: ${widget.target!.mrn} · ${widget.target!.name}',
                    style: const TextStyle(fontSize: 14, color: C.ink3), overflow: TextOverflow.ellipsis),
            ]),
          ),
          Expanded(child: result == null ? _pasteStep() : _review()),
          if (result != null) _footer(),
        ]),
      ),
    );
  }

  Widget _pasteStep() => ListView(padding: const EdgeInsets.all(24), children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('For handwritten files', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              _stepLine('1', 'In the Claude app, open your CardioReg Reader project and add photos of the file. '
                  'Cover the patient’s name first if you can.'),
              _stepLine('2', 'When Claude replies, tap Copy under the reply (or Share → CardioReg).'),
              _stepLine('3', 'Come back here and tap Paste. You will check every value before it is saved.'),
              const SizedBox(height: 18),
              SizedBox(
                height: 56,
                child: FilledButton.icon(
                  onPressed: () => _tryClipboard(),
                  icon: const Icon(Icons.content_paste),
                  label: const Text('Paste from clipboard'),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(color: C.redSoft, borderRadius: BorderRadius.circular(12)),
                  child: Text(error!, style: const TextStyle(color: C.red, fontSize: 14, fontWeight: FontWeight.w600)),
                ),
              ],
              const SizedBox(height: 24),
              const Text('Or paste it here', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2)),
              const SizedBox(height: 6),
              TextField(
                controller: paste,
                minLines: 4,
                maxLines: 10,
                style: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
                decoration: const InputDecoration(hintText: '{ "mrn": "…", … }'),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                    onPressed: () => _read(paste.text), child: const Text('Read')),
              ),
              const SizedBox(height: 18),
              const Text('First time? Settings › Claude Reader has the one-time setup.',
                  style: TextStyle(fontSize: 14, color: C.ink3)),
            ]),
          ),
        ),
      ]);

  Widget _stepLine(String n, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
              radius: 15,
              backgroundColor: C.blueSoft,
              child: Text(n, style: const TextStyle(color: C.blueDark, fontWeight: FontWeight.w700, fontSize: 14))),
          const SizedBox(width: 12),
          Expanded(child: Text(t, style: const TextStyle(fontSize: 15, height: 1.45, color: C.ink2))),
        ]),
      );

  Widget _review() {
    final r = result!;
    final rows = _rows();
    final counts = {for (final k in _Kind.values) k: rows.where((e) => e.$2 == k).length};
    final shown = rows.where((e) => e.$2.name == tab).toList();
    final mr = (r.values['mrn'] ?? '').toString();
    final imgs = widget.scanImages ?? const <String>[];
    return ListView(padding: EdgeInsets.all(isPhone(context) ? 16 : 24), children: [
      if (widget.intro != null) ...[
        Text(widget.intro!, style: const TextStyle(fontSize: 15, color: C.ink2, height: 1.45)),
        const SizedBox(height: 12),
      ],
      if (_weakScan) _claudeTip(rows.length),
      if (imgs.isNotEmpty) ...[
        const Text('Scanned pages · tap to zoom and compare', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2)),
        const SizedBox(height: 8),
        SizedBox(
          height: 120,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: imgs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) => Semantics(
              button: true,
              label: 'Page ${i + 1}, open full screen',
              child: InkWell(
                onTap: () => _viewPage(i),
                borderRadius: BorderRadius.circular(10),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(children: [
                    Image.file(File(imgs[i]), height: 120, width: 90, fit: BoxFit.cover, cacheWidth: 270),
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                        child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Text('The photos are deleted when you leave this screen.', style: TextStyle(fontSize: 13, color: C.ink3)),
        const SizedBox(height: 14),
      ],
      if (!mrConfirmed)
        _banner(
          color: C.redSoft,
          border: const Color(0xFFFDA29B),
          ink: const Color(0xFF7A271A),
          text: 'MR number does not match. The file says $mr; this record is ${widget.target!.mrn}. Is this the right patient?',
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('No, cancel')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: C.red),
                onPressed: () => setState(() => mrConfirmed = true),
                child: const Text('Yes, same patient')),
          ],
        ),
      if (widget.target == null && base != null)
        _banner(
          color: C.blueSoft,
          border: const Color(0xFFA4BCFD),
          ink: C.ink,
          text: 'MR $mr is already in CardioReg: ${base!.name.isEmpty ? 'no name' : base!.name}'
              '${base!.procedure.isEmpty ? '' : ' · ${base!.procedure}'}'
              '${base!.surgeryDate.isEmpty ? '' : ' on ${fmtDate(base!.surgeryDate)}'}. Where should these values go?',
          actions: [
            Pill(label: 'Into that record', selected: dest == 'existing', onTap: () => setState(() => dest = 'existing')),
            Pill(label: 'A new operation', selected: dest == 'newop', onTap: () => setState(() => dest = 'newop')),
          ],
        ),
      if (widget.target == null && base == null)
        _banner(
          color: C.greenSoft,
          border: const Color(0xFF86EFAC),
          ink: C.greenInk,
          text: mr.isEmpty
              ? 'No MR number found. A new patient will be created — add the MR number in the record.'
              : 'New patient: MR $mr is not on this tablet yet.',
          actions: const [],
        ),
      if (r.problems.isNotEmpty || r.notes != null)
        _banner(
          color: C.amberSoft,
          border: const Color(0xFFFCD34D),
          ink: const Color(0xFF78350F),
          text: [
            if (r.notes != null) 'Note from ${widget.sourceLabel}: ${r.notes}',
            ...r.problems,
          ].join('\n'),
          actions: const [],
        ),
      if (r.icu != null) _icuBanner(r.icu!),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: Text('${rows.length} values', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
        ),
      ]),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Segmented(
          options: [
            'Different · ${counts[_Kind.diff]}',
            'New · ${counts[_Kind.fresh]}',
            'Same · ${counts[_Kind.same]}',
          ],
          value: tab == 'diff'
              ? 'Different · ${counts[_Kind.diff]}'
              : tab == 'fresh'
                  ? 'New · ${counts[_Kind.fresh]}'
                  : 'Same · ${counts[_Kind.same]}',
          clearable: false,
          onChanged: (v) => setState(() => tab = v!.startsWith('Different') ? 'diff' : v.startsWith('New') ? 'fresh' : 'same'),
        ),
      ),
      const SizedBox(height: 12),
      if (shown.isEmpty)
        const Padding(
          padding: EdgeInsets.all(20),
          child: Text('Nothing here.', style: TextStyle(color: C.ink3, fontSize: 15)),
        ),
      for (final (k, kind) in shown) _row(k, kind),
    ]);
  }

  Widget _claudeTip(int found) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
        decoration: BoxDecoration(color: C.blueSoft, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.lightbulb_outline, color: C.blue),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Only $found ${found == 1 ? 'value' : 'values'} found',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
                const SizedBox(height: 4),
                const Text(
                    'If this page is handwritten, Import from Claude usually reads far more — history, grafts and valve details too.',
                    style: TextStyle(fontSize: 14, color: C.ink2, height: 1.4)),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.end, spacing: 4, runSpacing: 4, children: [
            TextButton(
              style: TextButton.styleFrom(foregroundColor: C.ink3),
              onPressed: () => setState(() => tipDismissed = true),
              child: const Text('Keep these'),
            ),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                  backgroundColor: C.surface, foregroundColor: C.blue, minimumSize: const Size(48, 44)),
              onPressed: _switchToClaude,
              icon: const Icon(Icons.content_paste_go_outlined, size: 20),
              label: const Text('Use Import from Claude'),
            ),
          ]),
        ]),
      );

  Widget _banner({required Color color, required Color border, required Color ink, required String text, required List<Widget> actions}) =>
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(text, style: TextStyle(fontSize: 14, color: ink, height: 1.45)),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 10, runSpacing: 10, children: actions),
          ],
        ]),
      );

  Widget _row(String k, _Kind kind) {
    final f = Fields.byKey[k]!;
    final r = result!;
    final cur = _against?.data[k];
    final unsure = r.uncertain.contains(k);
    final label = Row(children: [
      Flexible(child: Text(f.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
      if (unsure) ...[const SizedBox(width: 8), const Badge2('UNSURE', bg: C.amberChip, fg: C.amberInk)],
      if (_confirmed(k)) ...[
        const SizedBox(width: 8),
        const Icon(Icons.check_circle, size: 18, color: C.green),
        const SizedBox(width: 4),
        const Text('Confirmed', style: TextStyle(fontSize: 13, color: C.greenInk, fontWeight: FontWeight.w600)),
      ],
    ]);
    Widget body;
    if (kind == _Kind.diff) {
      final take = picks[k];
      Widget opt(bool v, String title, String value) => Expanded(
            child: Material(
              color: take == v ? C.blueSoft : C.surface,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: take == v ? C.blue : C.borderStrong, width: take == v ? 2 : 1)),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => picks[k] = v),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 12, color: C.ink3, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
          );
      body = Row(children: [
        opt(false, 'Keep (in record now)', _show(cur)),
        const SizedBox(width: 10),
        opt(true, 'Use ${widget.sourceLabel}’s', _show(r.values[k])),
      ]);
    } else {
      body = Row(children: [
        Expanded(
            child: Text(_show(r.values[k]),
                style: TextStyle(fontSize: 15, color: kind == _Kind.same ? C.ink3 : C.ink, fontWeight: FontWeight.w600))),
        if (kind == _Kind.fresh) const Badge2('NEW', bg: C.blueSoft, fg: C.blueDark),
        if (kind == _Kind.same) const Text('Same', style: TextStyle(color: C.ink3)),
      ]);
    }
    final src = widget.sources?[k];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.divider))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        label,
        if (src != null) ...[
          const SizedBox(height: 2),
          Text('Found: $src', style: const TextStyle(fontSize: 13, color: C.ink3)),
        ],
        const SizedBox(height: 8),
        body,
      ]),
    );
  }

  Widget _icuBanner(Map<String, Object?> icu) {
    final preview = mergeIcu(icuOf(_against?.data ?? const {}), icu, defaultStrengths());
    final arr = parseT(icu['arrival']);
    return _banner(
      color: C.blueSoft,
      border: const Color(0xFFA4BCFD),
      ink: C.ink,
      text: [
        'ICU flow sheet: ${describeIcu(icu)}${arr == null ? '' : ' · arrival ${fmtDate(icu['arrival'].toString().substring(0, 10))} '
            '${icu['arrival'].toString().substring(11)}'}.',
        'Added to ICU stay as amber rows — open ICU stay and check each hour against the sheet.',
        if (preview.keptChecked > 0) '${preview.keptChecked} rows you already checked are kept as they are.',
        if (preview.arrivalConflict != null) preview.arrivalConflict!,
      ].join('\n'),
      actions: const [],
    );
  }

  int get _icuRows {
    final icu = result?.icu;
    if (icu == null) return 0;
    return const ['readings', 'events', 'labs', 'fluids'].fold(0, (a, k) => a + ((icu[k] as List?)?.length ?? 0));
  }

  Widget _footer() {
    final rows = _rows();
    final undecided = rows.where((e) => e.$2 == _Kind.diff && !picks.containsKey(e.$1)).length;
    final n = rows.where((e) => e.$2 == _Kind.fresh).length + rows.where((e) => e.$2 == _Kind.diff && picks[e.$1] == true).length;
    final icuN = _icuRows;
    final blocked = !mrConfirmed || undecided > 0 || busy || (n == 0 && icuN == 0);
    final msg = !mrConfirmed
        ? 'Confirm the patient first.'
        : undecided > 0
            ? 'Choose a value for $undecided different ${undecided == 1 ? 'field' : 'fields'}.'
            : (widget.confirmedKeys?.isNotEmpty ?? false)
                ? 'Values you confirmed keep their tick; the rest are marked “to check” until confirmed.'
                : 'Imported values are marked “to check” in the record until confirmed.';
    final btn = SizedBox(
      height: 56,
      child: FilledButton(
          onPressed: blocked ? null : _apply,
          child: Text(icuN > 0
              ? (n == 0 ? 'Add ICU flow sheet' : 'Add $n values + ICU sheet')
              : n == 0
                  ? 'Nothing new to add'
                  : 'Add $n values')),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: const BoxDecoration(color: C.surface, border: Border(top: BorderSide(color: C.border))),
      child: isPhone(context)
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(msg, style: const TextStyle(fontSize: 13, color: C.ink3)),
              const SizedBox(height: 8),
              btn,
            ])
          : Row(children: [Expanded(child: Text(msg, style: const TextStyle(fontSize: 14, color: C.ink3))), btn]),
    );
  }
}
