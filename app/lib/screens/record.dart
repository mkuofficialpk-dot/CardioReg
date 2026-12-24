import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../calc/scores.dart' as calc;
import '../capture/handoff.dart';
import '../capture/ui/capture_entry.dart';
import '../capture/ui/pending_note.dart';
import '../data/checks.dart';
import '../data/icu.dart' show icuFilledKeys, icuHasUnchecked;
import '../domain/domain.dart';
import '../app/services.dart';
import '../fields.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/kit.dart' show menuItem;
import 'icu_panel.dart';
import '../features/case_summary/case_summary_model.dart';
import '../features/case_summary/case_summary_screen.dart';
import '../features/import_review/import_screen.dart';
import '../features/syntax/syntax_model.dart';
import '../features/syntax/syntax_screen.dart';
import 'scan.dart';

/// "62" → 62, "1.4" → 1.4, anything else stays as typed.
Object numOrText(String v) {
  final n = calc.toNum(v);
  if (n == null) return v;
  return n == n.roundToDouble() && !v.contains('.') ? n.toInt() : n;
}

class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key, required this.record, required this.person, this.startSection});
  final CaseRecord record;
  final Person person;
  final String? startSection;
  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

enum _Save { idle, pending, saving, saved, failed }

class _RecordScreenState extends State<RecordScreen> with UsesServices {
  late CaseRecord rec = widget.record.copy();
  late String sectionId = widget.startSection ?? Fields.sections.first.id;
  final ctrls = <String, TextEditingController>{};
  final scroll = ScrollController();
  final _undo = <(Map<String, Object?>, Set<String>)>[];
  String? _lastKey;
  DateTime _lastPush = DateTime(2000);
  final _changed = <String>{};
  Timer? _timer;
  _Save save = _Save.idle;
  ScaffoldMessengerState? _messenger;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  List<SectionDef> get visible => Fields.sections.where(rec.applies).toList();

  SectionDef get section {
    final v = visible;
    return v.firstWhere((s) => s.id == sectionId, orElse: () => v.first);
  }

  @override
  void dispose() {
    final waiting = _timer?.isActive ?? false;
    _timer?.cancel();
    if (waiting || save == _Save.failed) _saveOnClose();
    for (final c in ctrls.values) {
      c.dispose();
    }
    scroll.dispose();
    super.dispose();
  }

  /// The screen is gone by the time this ends, so a failure is said on whatever screen is open then.
  Future<void> _saveOnClose() async {
    try {
      await app.patients.save(rec, widget.person, changed: _changed);
    } catch (_) {
      _messenger?.showSnackBar(SnackBar(
          duration: const Duration(seconds: 12),
          content: Text('The last change to ${rec.name.isEmpty ? 'this record' : rec.name} could not be saved. Open the record and enter it again.')));
    }
  }

  TextEditingController _ctrl(String k) =>
      ctrls.putIfAbsent(k, () => TextEditingController(text: filled(rec.data[k]) ? '${rec.data[k]}' : ''));

  void _set(String k, Object? v) {
    final now = DateTime.now();
    if (k != _lastKey || now.difference(_lastPush) > const Duration(seconds: 2)) {
      _undo.add((jsonDecode(jsonEncode(rec.data)) as Map<String, Object?>, {...rec.unverified}));
      if (_undo.length > 40) _undo.removeAt(0);
    }
    _lastKey = k;
    _lastPush = now;
    if (v == null || (v is String && v.trim().isEmpty) || (v is List && v.isEmpty)) {
      rec.data.remove(k);
    } else {
      rec.data[k] = v;
    }
    rec.unverified.remove(k);
    calc.recalc(rec.data);
    if (k == '_icu') {
      // Still "to check" while any flow-sheet row read automatically is unconfirmed.
      if (icuHasUnchecked(rec.data)) rec.unverified.add('_icu');
      // The ICU timeline may have filled other fields (ventilation hours, drains…): refresh their boxes.
      for (final e in ctrls.entries) {
        final t = filled(rec.data[e.key]) ? '${rec.data[e.key]}' : '';
        if (e.value.text != t) e.value.text = t;
      }
    }
    _changed.add(k);
    setState(() => save = _Save.pending);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 600), _flush);
  }

  Future<void> _flush() async {
    if (!mounted) return;
    setState(() => save = _Save.saving);
    final changed = {..._changed};
    _changed.clear();
    try {
      await app.patients.save(rec, widget.person, changed: changed);
      if (mounted) setState(() => save = _Save.saved);
    } catch (_) {
      _changed.addAll(changed);
      if (mounted) {
        setState(() => save = _Save.failed);
      } else {
        await _saveOnClose();
      }
    }
  }

  void _undoLast() {
    if (_undo.isEmpty) return;
    final (data, unv) = _undo.removeLast();
    rec.data = data;
    rec.unverified = unv;
    _lastKey = null;
    for (final e in ctrls.entries) {
      final t = filled(rec.data[e.key]) ? '${rec.data[e.key]}' : '';
      if (e.value.text != t) e.value.text = t;
    }
    _changed.add('undo');
    setState(() => save = _Save.pending);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 300), _flush);
  }

  /// Confirms every amber value in a section at once (after checking the whole page). Undo is offered.
  void _confirmAll(SectionDef sec) {
    final keys = sec.fields.map((f) => f.k).where(rec.unverified.contains).toList();
    if (keys.isEmpty) return;
    _undo.add((jsonDecode(jsonEncode(rec.data)) as Map<String, Object?>, {...rec.unverified}));
    _lastKey = null;
    setState(() => rec.unverified.removeAll(keys));
    _changed.add('confirmed ${keys.join(', ')}');
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 300), _flush);
    toast(context, 'Confirmed ${keys.length} ${keys.length == 1 ? 'value' : 'values'} in ${sec.title}.',
        action: 'Undo', onAction: _undoLast);
  }

  void _confirm(String k) {
    setState(() => rec.unverified.remove(k));
    _changed.add('confirmed $k');
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 300), _flush);
  }

  void _go(String id) {
    setState(() => sectionId = id);
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> _delete() async {
    final ok = await confirm(context, 'Delete this record?',
        'It will disappear from the patient list. You can undo straight after, and it stays in the audit log.',
        'Delete record',
        danger: true);
    if (!ok || !mounted) return;
    _timer?.cancel();
    await app.patients.delete(rec, widget.person);
    save = _Save.saved; // nothing left to save on closing: that would bring the record back
    if (mounted) Navigator.of(context).pop(rec);
  }

  Future<void> _summary() async {
    if (_timer?.isActive ?? false) {
      _timer!.cancel();
      await _flush();
    }
    if (!mounted) return;
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => CaseSummaryScreen(model: CaseSummaryModel(rec.copy(), widget.person, app.audit))));
  }

  Future<void> _import({bool scan = false}) async {
    if (_timer?.isActive ?? false) {
      _timer!.cancel();
      await _flush();
    }
    if (!mounted) return;
    final updated = scan
        ? await scanForm(context, widget.person, target: rec)
        : await Navigator.of(context)
            .push<CaseRecord>(MaterialPageRoute(builder: (_) => ImportScreen(person: widget.person, target: rec)));
    if (updated == null || !mounted) return;
    setState(() {
      rec = updated.copy();
      for (final e in ctrls.entries) {
        final t = filled(rec.data[e.key]) ? '${rec.data[e.key]}' : '';
        if (e.value.text != t) e.value.text = t;
      }
    });
    toast(context, 'Imported values are marked amber. Check each one against the file and tap Confirm.');
  }

  /// Opens the capture module for this record (photos and PDFs of the patient's file, read section by section).
  Future<void> _capture() async {
    if (_timer?.isActive ?? false) {
      _timer!.cancel();
      await _flush();
    }
    if (!mounted) return;
    await CaptureEntry.open(
      context,
      caseId: rec.id,
      patientLabel: rec.name.isNotEmpty ? rec.name : 'MR ${rec.mrn}',
      onReview: _reviewCaptured,
    );
    if (mounted) setState(() => _captureVersion++);
  }

  int _captureVersion = 0;

  /// The capture module's values, in the same Import review as Claude's JSON.
  Future<bool> _reviewCaptured(CaptureHandoff h) async {
    final updated = await Navigator.of(context).push<CaseRecord>(MaterialPageRoute(
      builder: (_) => ImportScreen(
        person: widget.person,
        target: rec,
        preparsed: h.result,
        sources: h.sources,
        confirmedKeys: h.confirmed,
        intro: h.intro,
        sourceLabel: 'the file',
      ),
    ));
    if (updated == null || !mounted) return false;
    setState(() {
      rec = updated.copy();
      for (final e in ctrls.entries) {
        final t = filled(rec.data[e.key]) ? '${rec.data[e.key]}' : '';
        if (e.value.text != t) e.value.text = t;
      }
    });
    return true;
  }

  Future<void> _openSyntax() async {
    final model = SyntaxModel(record: rec);
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SyntaxScreen(
        model: model,
        onSave: (r) {
          _set('syntax', r.lesions);
          _set('syntax_diffuse', r.diffuse == 0 ? null : r.diffuse);
          _set('dominance', r.leftDominant ? 'Left' : 'Right');
          final Object v = r.score == r.score.roundToDouble() ? r.score.toInt() : r.score;
          _set('syntax_score', v);
          _ctrl('syntax_score').text = '$v';
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final showRail = w >= 900;
    final showScores = w >= 1180;
    final vis = visible;
    final sec = section;
    final idx = vis.indexOf(sec);
    return Scaffold(
      body: SafeArea(
        child: Row(children: [
          if (showRail) _SectionRail(rec: rec, sections: vis, current: sec.id, onPick: _go),
          Expanded(
            child: Column(children: [
              _header(),
              if (!showScores) _ScoreStrip(rec: rec),
              if (!showRail) _sectionDropdown(vis, sec),
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: _form(sec)),
                  if (showScores) _ScorePanel(rec: rec),
                ]),
              ),
              _footer(vis, idx),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _header() {
    final d = rec.data;
    final meta = [
      rec.mrn,
      [d['age'], d['sex']].where(filled).join(' '),
      rec.procedure,
      if (rec.surgeryDate.isNotEmpty) fmtDate(rec.surgeryDate),
    ].where((e) => e.isNotEmpty).join(' · ');
    final (icon, color, label) = switch (save) {
      _Save.pending || _Save.saving => (Icons.sync, C.ink3, 'Saving…'),
      _Save.failed => (Icons.error_outline, C.red, 'Not saved — tap to retry'),
      _ => (Icons.check, C.green, 'Saved'),
    };
    return Container(
      height: 84,
      padding: const EdgeInsets.only(left: 8, right: 20),
      decoration: const BoxDecoration(color: C.surface, border: Border(bottom: BorderSide(color: C.border))),
      child: Row(children: [
        IconButton(
            tooltip: 'Back to patients',
            style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back)),
        const SizedBox(width: 6),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(rec.name.isEmpty ? 'New patient' : rec.name,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(meta, style: const TextStyle(fontSize: 14, color: C.ink3, fontFeatures: tabular), overflow: TextOverflow.ellipsis),
          ]),
        ),
        Semantics(
          liveRegion: true,
          child: InkWell(
            onTap: save == _Save.failed ? _flush : null,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 6),
                if (!isPhone(context) || save == _Save.failed)
                  Text(label, style: TextStyle(fontSize: 14, color: save == _Save.failed ? C.red : C.ink3)),
              ]),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (isPhone(context))
          IconButton(tooltip: 'Undo', onPressed: _undo.isEmpty ? null : _undoLast, icon: const Icon(Icons.undo))
        else
          OutlinedButton.icon(
              onPressed: _undo.isEmpty ? null : _undoLast, icon: const Icon(Icons.undo, size: 20), label: const Text('Undo')),
        const SizedBox(width: 4),
        PopupMenuButton<String>(
          tooltip: 'More',
          icon: const Icon(Icons.more_vert),
          color: C.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          onSelected: (v) {
            if (v == 'delete') _delete();
            if (v == 'syntax') _openSyntax();
            if (v == 'import') _import();
            if (v == 'scan') _import(scan: true);
            if (v == 'capture') _capture();
            if (v == 'summary') _summary();
          },
          itemBuilder: (_) => [
            menuItem('summary', Icons.picture_as_pdf_outlined, 'Case summary (print or share PDF)'),
            menuItem('syntax', Icons.tune, 'SYNTAX calculator'),
            menuItem('capture', Icons.add_a_photo_outlined, 'Add the patient’s file to this record'),
            menuItem('scan', Icons.document_scanner_outlined, 'Scan printed form into this record'),
            menuItem('import', Icons.content_paste_go_outlined, 'Import from Claude into this record'),
            if (widget.person.canDelete) menuItem('delete', Icons.delete_outline, 'Delete record', danger: true),
          ],
        ),
      ]),
    );
  }

  Widget _sectionDropdown(List<SectionDef> vis, SectionDef sec) => Container(
        color: C.surface,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: DropdownButtonFormField<String>(
          value: sec.id,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Section'),
          items: [
            for (final s in vis)
              DropdownMenuItem(
                  value: s.id, child: Text('${s.title}  ·  ${rec.progress(s).filled}/${rec.progress(s).total}')),
          ],
          onChanged: (v) {
            if (v != null) _go(v);
          },
        ),
      );

  Widget _footer(List<SectionDef> vis, int idx) {
    final phone = isPhone(context);
    return Container(
      height: 76,
      padding: EdgeInsets.symmetric(horizontal: phone ? 12 : 24),
      decoration: const BoxDecoration(color: C.surface, border: Border(top: BorderSide(color: C.border))),
      child: Row(children: [
        if (idx > 0)
          Flexible(
            child: OutlinedButton.icon(
                onPressed: () => _go(vis[idx - 1].id),
                icon: const Icon(Icons.chevron_left),
                label: Text(phone ? 'Back' : vis[idx - 1].title, overflow: TextOverflow.ellipsis)),
          ),
        const Spacer(),
        if (idx < vis.length - 1)
          Flexible(
            flex: 3,
            child: FilledButton(
              onPressed: () => _go(vis[idx + 1].id),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(phone ? 'Next section' : 'Next: ${vis[idx + 1].title}', overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right),
              ]),
            ),
          )
        else
          FilledButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Done')),
      ]),
    );
  }

  Widget _form(SectionDef sec) {
    final p = rec.progress(sec);
    final toCheck = sec.fields.where((f) => rec.unverified.contains(f.k)).length;
    return LayoutBuilder(builder: (context, box) {
      final twoCol = box.maxWidth >= 620;
      final pad = isPhone(context) ? 32.0 : 56.0;
      final colW = twoCol ? (box.maxWidth - pad - 18) / 2 : box.maxWidth - pad;
      return ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(isPhone(context) ? 16 : 28, 20, isPhone(context) ? 16 : 28, 40),
        children: [
          CapturePendingNote(caseId: rec.id, onContinue: _capture, version: _captureVersion),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Expanded(child: Text(sec.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
            if (p.total > 0) Text('${p.filled} of ${p.total} filled', style: const TextStyle(fontSize: 14, color: C.ink3)),
          ]),
          if (toCheck > 0) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                  color: C.amberSoft, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFFCD34D))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.warning_amber_rounded, color: Color(0xFFB45309)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                        '$toCheck ${toCheck == 1 ? 'value was' : 'values were'} filled automatically. '
                        'Compare each amber value with the file and tap its Confirm button.',
                        style: const TextStyle(fontSize: 14, color: Color(0xFF78350F), height: 1.4)),
                  ),
                ]),
                if (toCheck > 1) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: C.amberInk,
                        side: const BorderSide(color: Color(0xFFF59E0B)),
                        backgroundColor: Colors.transparent,
                        minimumSize: const Size(48, 44),
                      ),
                      onPressed: () => _confirmAll(sec),
                      icon: const Icon(Icons.done_all, size: 20),
                      label: Text('I checked all $toCheck — confirm all'),
                    ),
                  ),
                ],
              ]),
            ),
          ],
          const SizedBox(height: 18),
          if (sec.id == 'icu') ...[
            IcuPanel(data: rec.data, onChanged: (v) => _set('_icu', v), onImport: () => _import()),
            const SizedBox(height: 22),
            const Text('Worked out from the ICU record', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('Ventilation hours, ICU hours, re-intubation, drains, peak creatinine and AKI are also filled in '
                'Post-op course (marked “from ICU”). Typing your own value there always wins.',
                style: TextStyle(fontSize: 13, color: C.ink3)),
            const SizedBox(height: 14),
          ],
          Wrap(spacing: 18, runSpacing: 18, children: [
            for (final f in sec.fields)
              SizedBox(width: _fullWidth(f) || !twoCol ? box.maxWidth - pad : colW, child: _field(f)),
          ]),
        ],
      );
    });
  }

  bool _fullWidth(FieldDef f) {
    if (f.type == 'ta' || f.type == 'l') return true;
    if (f.type == 's' && !_segmentable(f)) return true;
    return false;
  }

  bool _segmentable(FieldDef f) {
    final o = f.opts ?? const [];
    return o.length <= 4 && o.every((e) => e.length <= 14);
  }

  String? _warning(FieldDef f) => fieldWarning(f.k, rec.data);

  Widget _field(FieldDef f) {
    final unverified = rec.unverified.contains(f.k);
    final warn = _warning(f);
    Widget input;
    switch (f.type) {
      case 'c':
        input = _AutoValue(value: rec.data[f.k], help: f.help);
      case 'n':
      case 't':
      case 'ta':
        input = TextField(
          controller: _ctrl(f.k),
          keyboardType: f.type == 'n'
              ? const TextInputType.numberWithOptions(decimal: true, signed: true)
              : f.type == 'ta'
                  ? TextInputType.multiline
                  : TextInputType.text,
          inputFormatters: f.type == 'n' ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))] : null,
          textCapitalization: f.type == 'n' ? TextCapitalization.none : TextCapitalization.sentences,
          minLines: f.type == 'ta' ? 3 : 1,
          maxLines: f.type == 'ta' ? 8 : 1,
          style: TextStyle(fontSize: 17, fontFeatures: f.type == 'n' ? tabular : null),
          decoration: InputDecoration(
            filled: true,
            fillColor: unverified ? C.amberSoft : C.surface,
            enabledBorder: unverified
                ? OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.amber, width: 2))
                : null,
            suffixIcon: unverified ? _ConfirmButton(onTap: () => _confirm(f.k)) : null,
          ),
          onChanged: (v) => _set(f.k, f.type == 'n' ? numOrText(v) : v),
        );
      case 'd':
        input = _DateInput(value: rec.data[f.k]?.toString(), unverified: unverified, onChanged: (v) => _set(f.k, v),
            onConfirm: unverified ? () => _confirm(f.k) : null);
      case 's':
        final cur = rec.data[f.k]?.toString();
        input = _segmentable(f)
            ? Segmented(options: f.opts!, value: cur, expand: true, onChanged: (v) => _set(f.k, v))
            : Wrap(spacing: 8, runSpacing: 8, children: [
                for (final o in f.opts ?? const <String>[])
                  Pill(label: o, selected: cur == o, onTap: () => _set(f.k, cur == o ? null : o)),
              ]);
        if (unverified) {
          input = Row(children: [Expanded(child: input), const SizedBox(width: 8), _ConfirmButton(onTap: () => _confirm(f.k))]);
        }
      case 'l':
        input = _ListInput(def: f, value: (rec.data[f.k] as List?) ?? const [], onChanged: (v) => _set(f.k, v));
        if (f.k == 'inr_log') {
          input = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _InrChart(readings: (rec.data['inr_log'] as List?) ?? const [], target: rec.data['target_inr'], ttr: rec.data['ttr']),
            input,
          ]);
        }
        if (unverified) {
          input = Container(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            decoration: BoxDecoration(
                color: C.amberSoft, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.amber, width: 2)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              input,
              const SizedBox(height: 4),
              Align(alignment: Alignment.centerRight, child: _ConfirmButton(onTap: () => _confirm(f.k))),
            ]),
          );
        }
      default:
        input = const SizedBox.shrink();
    }
    final labelRow = Row(children: [
      Expanded(
          child: Text(f.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2))),
      if (f.k == 'syntax_score')
        TextButton.icon(onPressed: _openSyntax, icon: const Icon(Icons.calculate_outlined, size: 18), label: const Text('Calculator')),
      if (icuFilledKeys(rec.data).contains(f.k))
        InkWell(
          onTap: () => _go('icu'),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: C.autoBg, borderRadius: BorderRadius.circular(20)),
            child: const Text('from ICU', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.autoInk)),
          ),
        ),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      labelRow,
      const SizedBox(height: 6),
      input,
      if (unverified)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('Filled automatically — check against the file', style: TextStyle(fontSize: 13, color: C.amberInk)),
        )
      else if (warn != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(warn, style: const TextStyle(fontSize: 13, color: C.amberInk, fontWeight: FontWeight.w600)),
        )
      else if (f.help != null && f.type != 'c')
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(f.help!, style: const TextStyle(fontSize: 13, color: C.ink4)),
        ),
    ]);
  }
}

class _ConfirmButton extends StatelessWidget {
  const _ConfirmButton({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(5),
        child: FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: C.amberInk, minimumSize: const Size(44, 40), padding: const EdgeInsets.symmetric(horizontal: 12)),
          onPressed: onTap,
          child: const Text('Confirm', style: TextStyle(fontSize: 14)),
        ),
      );
}

class _AutoValue extends StatelessWidget {
  const _AutoValue({required this.value, this.help});
  final Object? value;
  final String? help;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: C.muted, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Expanded(
              child: Text(filled(value) ? '$value' : 'Fills in when the inputs are entered',
                  style: TextStyle(
                      fontSize: filled(value) ? 17 : 14, color: filled(value) ? C.ink : C.ink4, fontFeatures: tabular)),
            ),
            const Badge2('AUTO'),
          ]),
        ),
        if (help != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(help!, style: const TextStyle(fontSize: 13, color: C.ink4))),
      ]);
}

class _DateInput extends StatelessWidget {
  const _DateInput({required this.value, required this.onChanged, this.unverified = false, this.onConfirm});
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool unverified;
  final VoidCallback? onConfirm;

  Future<void> _pick(BuildContext context) async {
    final init = DateTime.tryParse(value ?? '') ?? DateTime.now();
    final d = await showDatePicker(
        context: context, initialDate: init, firstDate: DateTime(1990), lastDate: DateTime.now().add(const Duration(days: 730)));
    if (d != null) onChanged(isoDate(d));
  }

  @override
  Widget build(BuildContext context) {
    final has = filled(value);
    return Row(children: [
      Expanded(
        child: Material(
          color: unverified ? C.amberSoft : C.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: unverified ? C.amber : C.borderStrong, width: unverified ? 2 : 1)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _pick(context),
            child: Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(children: [
                Expanded(
                  child: Text(has ? fmtDate(value) : 'Choose date',
                      style: TextStyle(fontSize: 17, color: has ? C.ink : C.ink4, fontFeatures: tabular)),
                ),
                if (has)
                  IconButton(tooltip: 'Clear date', onPressed: () => onChanged(null), icon: const Icon(Icons.close, size: 20)),
                const Icon(Icons.calendar_today_outlined, size: 20, color: C.ink4),
              ]),
            ),
          ),
        ),
      ),
      if (!has) ...[
        const SizedBox(width: 8),
        OutlinedButton(onPressed: () => onChanged(isoDate(DateTime.now())), child: const Text('Today')),
      ],
      if (onConfirm != null) ...[const SizedBox(width: 8), _ConfirmButton(onTap: onConfirm!)],
    ]);
  }
}

/// Grafts and INR readings: rows of small records.
class _ListInput extends StatelessWidget {
  const _ListInput({required this.def, required this.value, required this.onChanged});
  final FieldDef def;
  final List value;
  final ValueChanged<List> onChanged;

  String _summary(Map r) {
    final cols = def.cols ?? const [];
    if (def.k == 'graft_list') {
      return [
        '${r['conduit'] ?? '?'} → ${r['target'] ?? '?'}',
        if (filled(r['config'])) r['config'],
        if (filled(r['flow'])) '${r['flow']} mL/min',
        if (filled(r['pi'])) 'PI ${r['pi']}',
      ].join(' · ');
    }
    if (def.k == 'inr_log') {
      return [
        if (filled(r['date'])) fmtDate(r['date']),
        if (filled(r['inr'])) 'INR ${r['inr']}',
        if (filled(r['dose'])) '${r['dose']} mg/day',
        if (filled(r['note'])) r['note'],
      ].join(' · ');
    }
    return cols.where((c) => filled(r[c.k])).map((c) => '${c.label}: ${r[c.k]}').join(' · ');
  }

  Future<void> _edit(BuildContext context, [int? index]) async {
    final start = index == null ? <String, Object?>{} : Map<String, Object?>.from(value[index] as Map);
    if (index == null && def.k == 'inr_log') start['date'] = isoDate(DateTime.now());
    if (index == null && def.k == 'graft_list') start['config'] = 'Single';
    final r = await showDialog<Map<String, Object?>>(
        context: context, builder: (_) => _RowEditor(def: def, initial: start, isNew: index == null));
    if (r == null) return;
    final next = [...value];
    if (index == null) {
      next.add(r);
    } else {
      next[index] = r;
    }
    if (def.k == 'inr_log') next.sort((a, b) => '${(a as Map)['date']}'.compareTo('${(b as Map)['date']}'));
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final rows = value.whereType<Map>().toList();
    final addLabel = def.k == 'graft_list' ? 'Add with details' : def.k == 'inr_log' ? 'Add INR reading' : 'Add row';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < rows.length; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.only(left: 14, right: 4),
          decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.border)),
          child: Row(children: [
            Expanded(child: Text(_summary(rows[i]), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            IconButton(tooltip: 'Edit', onPressed: () => _edit(context, i), icon: const Icon(Icons.edit_outlined)),
            IconButton(
                tooltip: 'Remove',
                onPressed: () => onChanged([...value]..removeAt(i)),
                icon: const Icon(Icons.close)),
          ]),
        ),
      if (def.k == 'graft_list') _GraftQuickAdd(onAdd: (c, t) => onChanged([...value, {'conduit': c, 'target': t, 'config': 'Single'}])),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(onPressed: () => _edit(context), icon: const Icon(Icons.add), label: Text(addLabel)),
      ),
    ]);
  }
}

class _RowEditor extends StatefulWidget {
  const _RowEditor({required this.def, required this.initial, required this.isNew});
  final FieldDef def;
  final Map<String, Object?> initial;
  final bool isNew;
  @override
  State<_RowEditor> createState() => _RowEditorState();
}

class _RowEditorState extends State<_RowEditor> {
  late final Map<String, Object?> r = {...widget.initial};
  late final ctrls = {
    for (final c in widget.def.cols ?? const <FieldCol>[])
      if (c.type == 'n' || c.type == 't') c.k: TextEditingController(text: filled(r[c.k]) ? '${r[c.k]}' : ''),
  };

  @override
  void dispose() {
    for (final c in ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cols = widget.def.cols ?? const <FieldCol>[];
    return AlertDialog(
      title: Text(widget.isNew ? widget.def.label : 'Edit', style: const TextStyle(fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final c in cols) ...[
              Text(c.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink2)),
              const SizedBox(height: 6),
              if (c.type == 's')
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final o in c.opts ?? const <String>[])
                    Pill(label: o, selected: r[c.k] == o, onTap: () => setState(() => r[c.k] = r[c.k] == o ? null : o)),
                ])
              else if (c.type == 'd')
                _DateInput(value: r[c.k]?.toString(), onChanged: (v) => setState(() => r[c.k] = v))
              else
                TextField(
                  controller: ctrls[c.k],
                  keyboardType: c.type == 'n' ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
                  style: const TextStyle(fontSize: 17),
                  onChanged: (v) => r[c.k] = c.type == 'n' ? numOrText(v) : v,
                ),
              const SizedBox(height: 16),
            ],
          ]),
        ),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(context, {
            for (final e in r.entries)
              if (filled(e.value)) e.key: e.value,
          }),
          child: Text(widget.isNew ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}

class _SectionRail extends StatelessWidget {
  const _SectionRail({required this.rec, required this.sections, required this.current, required this.onPick});
  final CaseRecord rec;
  final List<SectionDef> sections;
  final String current;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final all = rec.progress();
    return Container(
      width: 272,
      decoration: const BoxDecoration(color: C.surface, border: Border(right: BorderSide(color: C.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Expanded(child: Text('Record complete', style: TextStyle(fontSize: 13, color: C.ink3))),
              Text('${all.filled} / ${all.total}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, fontFeatures: tabular)),
            ]),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                  value: all.total == 0 ? 0 : all.filled / all.total, minHeight: 6, backgroundColor: C.divider, color: C.blue),
            ),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(10), children: [
            for (final s in sections) _item(s),
          ]),
        ),
      ]),
    );
  }

  Widget _item(SectionDef s) {
    final on = s.id == current;
    final p = rec.progress(s);
    final check = s.fields.where((f) => rec.unverified.contains(f.k)).length;
    final done = p.total > 0 && p.filled == p.total;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        selected: on,
        button: true,
        child: Material(
          color: on ? C.blueSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onPick(s.id),
            child: Container(
              constraints: const BoxConstraints(minHeight: 50),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                Expanded(
                  child: Text(s.title,
                      style: TextStyle(
                          fontSize: 15, color: on ? C.blueDark : C.ink2, fontWeight: on ? FontWeight.w600 : FontWeight.w500)),
                ),
                if (check > 0)
                  Badge2('$check', bg: C.amberChip, fg: C.amberInk)
                else if (done)
                  const Icon(Icons.check, color: C.green, size: 20, semanticLabel: 'Complete')
                else
                  Text('${p.filled}/${p.total}', style: const TextStyle(fontSize: 13, color: C.ink4, fontFeatures: tabular)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScorePanel extends StatelessWidget {
  const _ScorePanel({required this.rec});
  final CaseRecord rec;

  @override
  Widget build(BuildContext context) {
    final d = rec.data;
    Widget row(String k, String label, String unit) => Container(
          height: 46,
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.divider))),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 14, color: C.ink3))),
            Text(filled(d[k]) ? '${d[k]}$unit' : '—',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600, color: filled(d[k]) ? C.ink : C.ink4, fontFeatures: tabular)),
          ]),
        );
    final es = d['euroscore2'];
    final missing = [
      if (!filled(d['age'])) 'age',
      if (!filled(d['sex'])) 'sex',
      if (!filled(d['urgency'])) 'urgency',
      if (!filled(d['intervention_weight'])) 'weight of intervention',
    ];
    return Container(
      width: 280,
      decoration: const BoxDecoration(color: Color(0xFFFAFBFC), border: Border(left: BorderSide(color: C.border))),
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 24), children: [
        Panel(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('EuroSCORE II', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink3)),
            const SizedBox(height: 4),
            Text(es == null ? '—' : '$es%',
                style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w700, letterSpacing: -0.5, fontFeatures: tabular)),
            const SizedBox(height: 4),
            Text(
                es != null
                    ? 'Predicted in-hospital mortality · updates as you type'
                    : 'Needs ${missing.join(', ')}',
                style: const TextStyle(fontSize: 13, color: C.ink4, height: 1.35)),
          ]),
        ),
        const SizedBox(height: 16),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            row('bmi', 'BMI', ''),
            row('bsa', 'BSA', ' m²'),
            row('crcl', 'CrCl', ' mL/min'),
            row('syntax_score', 'SYNTAX', ''),
            row('ttr', 'TTR', '%'),
          ]),
        ),
        const SizedBox(height: 16),
        Text('Created by ${rec.createdBy ?? '—'}', style: const TextStyle(fontSize: 13, color: C.ink3)),
        const SizedBox(height: 4),
        Text('Last change by ${rec.updatedBy ?? '—'}', style: const TextStyle(fontSize: 13, color: C.ink3)),
      ]),
    );
  }
}

/// Scores in one line, for screens too narrow for the side panel.
class _ScoreStrip extends StatelessWidget {
  const _ScoreStrip({required this.rec});
  final CaseRecord rec;
  @override
  Widget build(BuildContext context) {
    final d = rec.data;
    final items = [
      ('EuroSCORE II', d['euroscore2'], '%'),
      ('BMI', d['bmi'], ''),
      ('BSA', d['bsa'], ' m²'),
      ('CrCl', d['crcl'], ''),
      ('SYNTAX', d['syntax_score'], ''),
      ('TTR', d['ttr'], '%'),
    ];
    return Container(
      height: 52,
      decoration: const BoxDecoration(color: Color(0xFFFAFBFC), border: Border(bottom: BorderSide(color: C.border))),
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
        for (final it in items)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: C.surface, borderRadius: BorderRadius.circular(18), border: Border.all(color: C.border)),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${it.$1} ', style: const TextStyle(fontSize: 13, color: C.ink3)),
              TextSpan(
                  text: filled(it.$2) ? '${it.$2}${it.$3}' : '—',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, fontFeatures: tabular)),
            ])),
          ),
      ]),
    );
  }
}

/// One-tap graft entry: pick the conduit, then tap a target — each tap adds a graft.
class _GraftQuickAdd extends StatefulWidget {
  const _GraftQuickAdd({required this.onAdd});
  final void Function(String conduit, String target) onAdd;
  @override
  State<_GraftQuickAdd> createState() => _GraftQuickAddState();
}

class _GraftQuickAddState extends State<_GraftQuickAdd> {
  String conduit = 'SVG';
  @override
  Widget build(BuildContext context) {
    final cols = Fields.byKey['graft_list']?.cols ?? const <FieldCol>[];
    final conduits = cols.firstWhere((c) => c.k == 'conduit', orElse: () => const FieldCol('', '', '', [])).opts ?? const [];
    final targets = cols.firstWhere((c) => c.k == 'target', orElse: () => const FieldCol('', '', '', [])).opts ?? const [];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: const Color(0xFFF9FAFB), borderRadius: BorderRadius.circular(12), border: Border.all(color: C.borderStrong)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Quick add: choose the conduit, then tap each target', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink3)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in conduits) Pill(label: c, selected: conduit == c, onTap: () => setState(() => conduit = c)),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in targets)
            ActionChip(
              label: Text('$conduit → $t', style: const TextStyle(fontSize: 14)),
              avatar: const Icon(Icons.add, size: 18),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              backgroundColor: C.surface,
              shape: const StadiumBorder(side: BorderSide(color: C.borderStrong)),
              onPressed: () {
                widget.onAdd(conduit, t);
                toast(context, 'Added $conduit → $t');
              },
            ),
        ]),
      ]),
    );
  }
}

/// INR over time with the target range shaded; out-of-range readings in red.
class _InrChart extends StatelessWidget {
  const _InrChart({required this.readings, required this.target, required this.ttr});
  final List readings;
  final Object? target, ttr;

  @override
  Widget build(BuildContext context) {
    final pts = <(DateTime, double)>[
      for (final r in readings.whereType<Map>())
        if (DateTime.tryParse('${r['date'] ?? ''}') case final d?)
          if (calc.toNum(r['inr']) case final v?) (d, v),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    if (pts.length < 2) return const SizedBox.shrink();
    final rg = calc.parseRange(target);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('INR over time', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
          if (filled(ttr)) Text('TTR $ttr%', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: C.blueDark)),
        ]),
        if (rg == null)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Set the target INR to see the range and TTR.', style: TextStyle(fontSize: 12, color: C.amberInk)),
          ),
        const SizedBox(height: 8),
        Semantics(
          label: 'INR chart, ${pts.length} readings${rg == null ? '' : ', target ${rg.$1} to ${rg.$2}'}',
          child: SizedBox(height: 150, width: double.infinity, child: CustomPaint(painter: _InrPainter(pts, rg))),
        ),
        const SizedBox(height: 4),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(fmtDate(isoDate(pts.first.$1)), style: const TextStyle(fontSize: 11, color: C.ink3)),
          Text(fmtDate(isoDate(pts.last.$1)), style: const TextStyle(fontSize: 11, color: C.ink3)),
        ]),
      ]),
    );
  }
}

class _InrPainter extends CustomPainter {
  _InrPainter(this.pts, this.range);
  final List<(DateTime, double)> pts;
  final (double, double)? range;

  @override
  void paint(Canvas canvas, Size size) {
    const lo = 1.0, hi = 5.0;
    final t0 = pts.first.$1.millisecondsSinceEpoch.toDouble();
    final span = (pts.last.$1.millisecondsSinceEpoch - t0).toDouble().clamp(1, double.infinity);
    double x(DateTime d) => 8 + (size.width - 16) * (d.millisecondsSinceEpoch - t0) / span;
    double y(double v) => size.height - 8 - (size.height - 16) * ((v.clamp(lo, hi) - lo) / (hi - lo));
    final grid = Paint()
      ..color = const Color(0xFFEEF1F4)
      ..strokeWidth = 1;
    for (var v = 1.0; v <= 5; v++) {
      canvas.drawLine(Offset(0, y(v)), Offset(size.width, y(v)), grid);
    }
    if (range != null) {
      canvas.drawRect(Rect.fromLTRB(0, y(range!.$2), size.width, y(range!.$1)), Paint()..color = const Color(0x3316A34A));
    }
    final line = Paint()
      ..color = C.blue
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(x(pts.first.$1), y(pts.first.$2));
    for (final p in pts.skip(1)) {
      path.lineTo(x(p.$1), y(p.$2));
    }
    canvas.drawPath(path, line);
    for (final p in pts) {
      final inRange = range == null || (p.$2 >= range!.$1 && p.$2 <= range!.$2);
      canvas.drawCircle(Offset(x(p.$1), y(p.$2)), 5, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(x(p.$1), y(p.$2)), 4, Paint()..color = inRange ? C.blue : C.red);
    }
  }

  @override
  bool shouldRepaint(_InrPainter old) => old.pts != pts || old.range != range;
}
