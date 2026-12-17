// One value: where it was found on the photo, why it needs a look, and an editor for its type.
// "Save and confirm" marks it checked. Design v4 screens 35-36c.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../fields.dart';
import '../../theme.dart';
import '../model/capture_section.dart';
import '../reading/read_result.dart';
import '../session/capture_controller.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';

/// A value shown in a list ("12.8", "LIMA → LAD", "Yes").
String showValue(FieldDef? f, Object? v) {
  if (v == null) return '';
  if (v is num) return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  if (v is List) {
    if (f?.k == 'graft_list') {
      return [for (final r in v) if (r is Map) '${r['conduit'] ?? '?'} → ${r['target'] ?? '?'}'].join(', ');
    }
    return v.length == 1 ? '1 row' : '${v.length} rows';
  }
  return v.toString();
}

/// The part of a page where a value was found, with the spot marked. Tapping does nothing; it is a reference.
class SourceCrop extends StatefulWidget {
  const SourceCrop({super.key, required this.controller, required this.pageId, this.box, this.height = 160});
  final CaptureController controller;
  final String pageId;

  /// [ymin, xmin, ymax, xmax] in 0-1000; null shows the whole page.
  final List<double>? box;
  final double height;

  @override
  State<SourceCrop> createState() => _SourceCropState();
}

class _SourceCropState extends State<SourceCrop> {
  late final Future<(ui.Image, double)?> _image = _load();

  double get height => widget.height;
  List<double>? get box => widget.box;

  @override
  void dispose() {
    _image.then((v) => v?.$1.dispose());
    super.dispose();
  }

  Future<(ui.Image, double)?> _load() async {
    final bytes = await widget.controller.lookBytes(widget.pageId);
    if (bytes == null) return null;
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1400);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return (frame.image, frame.image.width / frame.image.height);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<(ui.Image, double)?>(
        future: _image,
        builder: (context, snap) {
          final data = snap.data;
          if (data == null) return SizedBox(height: height, child: const ColoredBox(color: C.muted));
          final (image, ratio) = data;
          return LayoutBuilder(builder: (context, cons) {
            final cw = cons.maxWidth;
            final b = box;
            // Region to show: the box with room around it, at least 40 % of the page wide.
            var x0 = 0.0, x1 = 1.0, y0 = 0.0, y1 = 1.0;
            if (b != null) {
              final bx0 = b[1] / 1000, by0 = b[0] / 1000, bx1 = b[3] / 1000, by1 = b[2] / 1000;
              final w = math.min(1.0, math.max(0.4, bx1 - bx0 + 0.3)), cx = (bx0 + bx1) / 2;
              x0 = math.min(1.0 - w, math.max(0.0, cx - w / 2));
              x1 = x0 + w;
              const pad = 0.06;
              y0 = math.max(0.0, by0 - pad);
              y1 = math.min(1.0, by1 + pad);
            }
            final pw = cw / (x1 - x0), ph = pw / ratio;
            final h = b == null ? height : math.min(240.0, math.max(80.0, (y1 - y0) * ph));
            return ClipRRect(
              borderRadius: BorderRadius.circular(CaptureTokens.rChip),
              child: SizedBox(
                width: cw,
                height: h,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: pw,
                    maxWidth: pw,
                    minHeight: ph,
                    maxHeight: ph,
                    child: Transform.translate(
                      offset: Offset(-x0 * pw, b == null ? 0 : -y0 * ph),
                      child: Stack(children: [
                        Positioned.fill(child: RawImage(image: image, fit: BoxFit.fill)),
                        if (b != null)
                          Positioned(
                            left: b[1] / 1000 * pw - 4,
                            top: b[0] / 1000 * ph - 4,
                            width: (b[3] - b[1]) / 1000 * pw + 8,
                            height: (b[2] - b[0]) / 1000 * ph + 8,
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border.all(color: C.amber, width: 2.5),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          });
        },
      );
}

/// Opens the value sheet. [key] may be a field the reader did not fill ("Type it", "Add a graft").
/// [row] edits one row of a list field (null = add a row).
Future<void> openValueSheet(
  BuildContext context, {
  required CaptureController controller,
  required CaptureSection section,
  required String key,
  int? row,
  bool newRow = false,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => CaptureTheme(
          child: _ValueSheet(controller: controller, section: section, k: key, row: row, newRow: newRow)),
    );

class _ValueSheet extends StatefulWidget {
  const _ValueSheet({required this.controller, required this.section, required this.k, this.row, this.newRow = false});
  final CaptureController controller;
  final CaptureSection section;
  final String k;
  final int? row;
  final bool newRow;

  @override
  State<_ValueSheet> createState() => _ValueSheetState();
}

class _ValueSheetState extends State<_ValueSheet> {
  CaptureController get c => widget.controller;
  FieldDef? get f => Fields.byKey[widget.k];
  late Object? _value;
  final Map<String, TextEditingController> _text = {};
  String? _error;

  bool get _isList => f?.type == 'l';

  @override
  void initState() {
    super.initState();
    final current = c.valuesOf(widget.section)[widget.k];
    if (_isList) {
      final rows = [for (final r in (current as List? ?? const [])) if (r is Map) r.cast<String, Object?>()];
      _value = widget.newRow || widget.row == null || widget.row! >= rows.length ? <String, Object?>{} : {...rows[widget.row!]};
    } else {
      _value = current;
    }
  }

  @override
  void dispose() {
    for (final t in _text.values) {
      t.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(String id, Object? v) =>
      _text.putIfAbsent(id, () => TextEditingController(text: v == null ? '' : showValue(null, v)));

  Object? _parse(String type, String text) {
    final t = text.trim();
    if (t.isEmpty) return null;
    if (type == 'n') {
      final n = num.tryParse(t.replaceAll(',', ''));
      if (n == null) throw const FormatException('Type a number.');
      return n == n.roundToDouble() ? n.toInt() : n;
    }
    return t;
  }

  Future<void> _save() async {
    final field = f;
    try {
      Object? out;
      if (_isList) {
        final row = <String, Object?>{...(_value as Map).cast<String, Object?>()};
        for (final col in field?.cols ?? const <FieldCol>[]) {
          if (col.type == 's' || col.type == 'd') continue;
          final ctl = _text[col.k];
          if (ctl != null) row[col.k] = _parse(col.type, ctl.text);
        }
        row.removeWhere((_, v) => v == null);
        final rows = [
          for (final r in (c.valuesOf(widget.section)[widget.k] as List? ?? const [])) if (r is Map) r.cast<String, Object?>(),
        ];
        if (widget.newRow || widget.row == null || widget.row! >= rows.length) {
          if (row.isNotEmpty) rows.add(row);
        } else {
          rows[widget.row!] = row;
        }
        out = rows;
      } else if (field != null && (field.type == 'n' || field.type == 't' || field.type == 'ta')) {
        out = _parse(field.type, _text['v']?.text ?? '');
      } else {
        out = _value;
      }
      if (out == null || (out is List && out.isEmpty)) {
        setState(() => _error = 'Type a value, or remove it.');
        return;
      }
      await c.setValue(widget.section, widget.k, out);
      if (mounted) Navigator.of(context).pop();
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = c.resultOf(widget.section);
    final ev = result?.evidenceFor(widget.k) ?? ValueEvidence.none;
    final read = c.readOf(widget.section);
    final confirmed = c.confirmedOf(widget.section).contains(widget.k);
    final source = ev.sources.firstOrNull;
    final pageId = source != null && read != null && source.page >= 1 && source.page <= read.readPageIds.length
        ? read.readPageIds[source.page - 1]
        : null;
    final label = f?.label ?? widget.k;
    final exists = c.valuesOf(widget.section).containsKey(widget.k);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(_isList ? (widget.newRow ? 'Add to $label' : label) : label,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: C.ink)),
          const SizedBox(height: 12),
          if (pageId != null) ...[
            SourceCrop(controller: c, pageId: pageId, box: source!.box),
            const SizedBox(height: 8),
            Text(
              [
                'Photo ${source.page}',
                if (source.asWritten != null) 'found "${source.asWritten}"',
              ].join(', '),
              style: const TextStyle(fontSize: 13, color: C.ink3),
            ),
          ],
          if (ev.status == Evidence.red && ev.reasons.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: C.redSoft, borderRadius: BorderRadius.circular(CaptureTokens.rChip)),
              child: Text(
                'Look at this: ${ev.reasons.join('; ')}.',
                style: const TextStyle(fontSize: 14, color: C.red, height: 1.4),
              ),
            ),
          ],
          if (ev.alternatives.isNotEmpty && !_isList) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (v, page) in ev.alternatives)
                ActionChip(
                  label: Text('Use ${showValue(f, v)}${page == null ? '' : ' (photo $page)'}'),
                  onPressed: () => setState(() {
                    _value = v;
                    _ctl('v', null).text = showValue(f, v);
                  }),
                ),
            ]),
          ],
          const SizedBox(height: 16),
          _editor(),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(fontSize: 13, color: C.red)),
          ],
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: Text(confirmed ? 'Save' : 'Save and confirm')),
          const SizedBox(height: 6),
          if (exists && !_isList && confirmed)
            TextButton(
              onPressed: () async {
                await c.unconfirm(widget.section, widget.k);
                if (context.mounted) Navigator.of(context).pop();
              },
              child: const Text('Mark as not checked'),
            ),
          if (exists && (!_isList || !widget.newRow))
            TextButton(
              style: TextButton.styleFrom(foregroundColor: C.red),
              onPressed: () async {
                if (_isList && widget.row != null) {
                  final rows = [
                    for (final r in (c.valuesOf(widget.section)[widget.k] as List? ?? const [])) if (r is Map) r,
                  ]..removeAt(widget.row!);
                  if (rows.isEmpty) {
                    await c.removeValue(widget.section, widget.k);
                  } else {
                    await c.setValue(widget.section, widget.k, rows, confirm: false);
                  }
                } else {
                  await c.removeValue(widget.section, widget.k);
                }
                if (context.mounted) Navigator.of(context).pop();
              },
              child: Text(_isList ? 'Remove this row' : 'Remove this value'),
            ),
        ]),
      ),
    );
  }

  Widget _editor() {
    final field = f;
    if (field == null) {
      return Text(showValue(null, _value), style: const TextStyle(fontSize: 16));
    }
    if (_isList) {
      final row = (_value as Map).cast<String, Object?>();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final col in field.cols ?? const <FieldCol>[]) ...[
          Text(col.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink2)),
          const SizedBox(height: 6),
          _typed(col.type, col.opts, row[col.k], (v) => setState(() => row[col.k] = v), col.k),
          const SizedBox(height: 12),
        ],
      ]);
    }
    return _typed(field.type, field.opts, _value, (v) => setState(() => _value = v), 'v');
  }

  Widget _typed(String type, List<String>? opts, Object? value, ValueChanged<Object?> set, String id) {
    switch (type) {
      case 's':
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in opts ?? const <String>[])
            ChoiceChip(
              label: Text(o),
              selected: value?.toString() == o,
              onSelected: (_) => set(o),
              selectedColor: C.blueSoft,
              labelStyle: TextStyle(color: value?.toString() == o ? C.blue : C.ink, fontWeight: FontWeight.w600),
            ),
        ]);
      case 'd':
        final d = DateTime.tryParse(value?.toString() ?? '');
        return OutlinedButton.icon(
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: d ?? DateTime.now(),
              firstDate: DateTime(1990),
              lastDate: DateTime.now().add(const Duration(days: 366)),
            );
            if (picked != null) {
              set('${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}');
            }
          },
          icon: const Icon(Icons.event_outlined),
          label: Text(value?.toString() ?? 'Choose the date'),
        );
      default:
        return TextField(
          controller: _ctl(id, value),
          keyboardType: type == 'n' ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
          minLines: type == 'ta' ? 3 : 1,
          maxLines: type == 'ta' ? 8 : 1,
          style: const TextStyle(fontSize: 18),
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(CaptureTokens.rCard)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          ),
        );
    }
  }
}

/// Small status label at the right of a value: Unsure, Pages differ, To check, Confirmed.
class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.evidence, required this.confirmed});
  final ValueEvidence evidence;
  final bool confirmed;

  static String redWord(ValueEvidence e) {
    final r = e.reasons.join(' ').toLowerCase();
    if (r.contains('differ') || r.contains('disagree')) return 'Pages differ';
    if (r.contains('unsure') || r.contains('not sure')) return 'Unsure';
    if (r.contains('range')) return 'Out of range';
    return 'Check';
  }

  @override
  Widget build(BuildContext context) {
    final (Color dot, String word) = confirmed
        ? (C.green, 'Confirmed')
        : switch (evidence.status) {
            Evidence.red => (C.red, redWord(evidence)),
            Evidence.green => (C.green, 'Reader agreed'),
            Evidence.amber => (C.amber, 'To check'),
          };
    final ink = confirmed ? C.greenInk : (evidence.status == Evidence.red ? C.red : CaptureTokens.warnAction);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
      const SizedBox(width: 5),
      Text(word, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ink)),
    ]);
  }
}
