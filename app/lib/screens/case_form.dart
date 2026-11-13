import 'package:flutter/material.dart';

import '../data.dart';
import '../fields.dart';
import '../theme.dart';
import 'scan.dart';

/// The full registry form for one surgery: patient details + all operation sections.
class CaseFormScreen extends StatefulWidget {
  final CaseData data;
  final ScanResult? scan; // values read from photos, applied when the form opens
  const CaseFormScreen({super.key, required this.data, this.scan});
  @override
  State<CaseFormScreen> createState() => _CaseFormScreenState();
}

class _CaseFormScreenState extends State<CaseFormScreen> {
  late CaseData c;
  bool _dirty = false;
  bool _saving = false;
  List<String> _people = [];
  final Set<String> _collapsed = {};

  @override
  void initState() {
    super.initState();
    c = widget.data;
    _loadPeople();
    if (widget.scan != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => applyScan(widget.scan!));
    }
  }

  Future<void> _loadPeople() async {
    try {
      final s = await Repo.surgeons();
      if (mounted) setState(() => _people = s.map((e) => e['name'] as String).toList());
    } catch (_) {}
  }

  void _edit(String k, dynamic v) {
    setState(() {
      c.set(k, v);
      c.ai.remove(k);
      c.uncertain.remove(k);
      _dirty = true;
    });
  }

  /// Puts photo-read values into the form: empty fields are filled; differing values are offered for review.
  Future<void> applyScan(ScanResult r) async {
    final conflicts = <String>[];
    var filled = 0;
    r.fields.forEach((k, v) {
      final f = Fields.byKey[k];
      if (f == null || f.type == 'c') return;
      if (f.type == 'l') {
        final rows = (v as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        final target = k == 'graft_list' ? c.grafts : c.inr;
        for (final row in rows) {
          final dup = target.any((t) => row.entries.every((e) => t[e.key]?.toString() == e.value?.toString()));
          if (!dup) target.add(row);
        }
        c.ai.add(k);
        filled++;
        return;
      }
      if (!c.isFilled(k)) {
        c.set(k, v);
        c.ai.add(k);
        if (r.uncertain.contains(k)) c.uncertain.add(k);
        filled++;
      } else if (c.get(k).toString().toLowerCase() != v.toString().toLowerCase()) {
        if (f.type == 'ta') {
          c.set(k, '${c.get(k)}\n— $v');
          c.ai.add(k);
          filled++;
        } else {
          conflicts.add(k);
        }
      }
    });
    setState(() {
      c.version++;
      _dirty = true;
    });
    if (conflicts.isNotEmpty && mounted) {
      final chosen = await showDialog<Set<String>>(context: context, builder: (_) => _ConflictDialog(c: c, r: r, keys: conflicts));
      if (chosen != null && chosen.isNotEmpty) {
        setState(() {
          for (final k in chosen) {
            c.set(k, r.fields[k]);
            c.ai.add(k);
          }
          filled += chosen.length;
          c.version++;
        });
      }
    }
    if (mounted) {
      showMessage(context, '$filled field${filled == 1 ? '' : 's'} filled from photos — check the purple ones.');
      if (r.notes.isNotEmpty) {
        showDialog(context: context, builder: (_) => AlertDialog(title: const Text('Notes from the photos'), content: Text(r.notes.join('\n\n')),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))]));
      }
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final fresh = await Repo.saveCase(c);
      if (!mounted) return;
      setState(() {
        c = fresh;
        _dirty = false;
        _saving = false;
      });
      showMessage(context, 'Saved');
    } on SaveException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, e.message, error: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save — check the internet and try again.', error: true);
    }
  }

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    final r = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Unsaved changes'),
        content: const Text('Save before leaving?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'discard'), child: const Text('Discard')),
          FilledButton(onPressed: () => Navigator.pop(context, 'save'), child: const Text('Save')),
        ],
      ),
    );
    if (r == 'save') {
      await _save();
      return !_dirty;
    }
    return r == 'discard';
  }

  Future<void> _scanMore() async {
    final r = await Navigator.push<ScanResult>(context, MaterialPageRoute(builder: (_) => ScanScreen(returnResult: true, myName: '')));
    if (r != null) applyScan(r);
  }

  @override
  Widget build(BuildContext context) {
    final aiCount = c.ai.length;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text([
              if (c.patient['mrn'] != null) 'MR# ${c.patient['mrn']}',
              '${c.completeness}% complete',
              if (aiCount > 0) '$aiCount to verify',
            ].join('  ·  '), style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
          actions: [
            IconButton(tooltip: 'Read more pages', icon: const Icon(Icons.photo_camera_outlined), onPressed: _scanMore),
            if (aiCount > 0)
              TextButton(
                onPressed: () => setState(() {
                  c.ai.clear();
                  c.uncertain.clear();
                  _dirty = true;
                }),
                child: Text('Verify all ($aiCount)'),
              ),
            const SizedBox(width: 4),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _saving ? null : _save,
          icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save),
          label: Text(_dirty ? 'Save' : 'Saved'),
          backgroundColor: _dirty ? teal : Colors.grey.shade400,
          foregroundColor: Colors.white,
        ),
        body: LayoutBuilder(builder: (context, box) {
          final cols = box.maxWidth > 1000 ? 3 : (box.maxWidth > 620 ? 2 : 1);
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
            children: [
              if (aiCount > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Wrap(spacing: 14, runSpacing: 4, children: [
                    _legend(aiFill, aiPurple, 'Filled from photo — check against file'),
                    _legend(warnFill, warnInk, 'Hard to read — check carefully'),
                    const Text('Editing a field marks it checked.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                  ]),
                ),
              ...Fields.sections.map((s) => _section(s, cols, box.maxWidth)),
            ],
          );
        }),
      ),
    );
  }

  Widget _legend(Color fill, Color ink, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 14, height: 14, decoration: BoxDecoration(color: fill, border: Border.all(color: ink), borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(fontSize: 12, color: Colors.black54)),
      ]);

  Widget _section(SectionDef s, int cols, double width) {
    final inputs = s.fields.where((f) => f.type != 'c').toList();
    final done = inputs.where((f) => c.isFilled(f.k)).length;
    final open = !_collapsed.contains(s.id);
    final gap = 12.0;
    final cellW = (width - 24 - 32 - gap * (cols - 1)) / cols;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => setState(() => open ? _collapsed.add(s.id) : _collapsed.remove(s.id)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(children: [
              Icon(open ? Icons.expand_more : Icons.chevron_right, color: Colors.black54),
              const SizedBox(width: 6),
              Expanded(child: Text(s.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
              Text('$done/${inputs.length}', style: const TextStyle(color: Colors.black54, fontSize: 12)),
            ]),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Wrap(
              spacing: gap,
              runSpacing: gap,
              children: s.fields.map((f) {
                final full = f.type == 'ta' || f.type == 'l';
                return SizedBox(width: full ? double.infinity : cellW, child: _field(f));
              }).toList(),
            ),
          ),
      ]),
    );
  }

  InputDecoration _deco(FieldDef f) {
    final isAi = c.ai.contains(f.k);
    final unsure = c.uncertain.contains(f.k);
    return InputDecoration(
      labelText: f.label,
      helperText: f.help,
      helperMaxLines: 2,
      fillColor: unsure ? warnFill : (isAi ? aiFill : Colors.white),
      suffixIcon: unsure
          ? const Tooltip(message: 'Hard to read — check', child: Icon(Icons.help_outline, color: warnInk, size: 18))
          : (isAi ? const Tooltip(message: 'Filled from photo', child: Icon(Icons.auto_awesome, color: aiPurple, size: 18)) : null),
    );
  }

  Widget _field(FieldDef f) {
    final key = ValueKey('${f.k}-${c.version}');
    final v = c.get(f.k);
    switch (f.type) {
      case 'c':
        return InputDecorator(
          decoration: InputDecoration(labelText: '${f.label} (auto)', helperText: f.help, helperMaxLines: 2, fillColor: const Color(0xFFEAF4F2)),
          child: Text(v == null ? '—' : v.toString(), style: const TextStyle(fontWeight: FontWeight.w700, color: teal)),
        );
      case 's':
        final opts = f.opts ?? const <String>[];
        final current = v?.toString();
        return DropdownButtonFormField<String>(
          key: key,
          initialValue: current != null && opts.contains(current) ? current : null,
          isExpanded: true,
          decoration: _deco(f),
          items: [
            const DropdownMenuItem<String>(value: '', child: Text('—')),
            ...opts.map((o) => DropdownMenuItem<String>(value: o, child: Text(o, overflow: TextOverflow.ellipsis))),
          ],
          onChanged: (x) => _edit(f.k, (x == null || x.isEmpty) ? null : x),
        );
      case 'd':
        return _DateField(key: key, label: f.label, value: v?.toString(), decoration: _deco(f), onChanged: (x) => _edit(f.k, x));
      case 'l':
        return _ListEditor(
          key: key,
          field: f,
          rows: f.k == 'graft_list' ? c.grafts : c.inr,
          isAi: c.ai.contains(f.k),
          onChanged: () => setState(() {
            c.ai.remove(f.k);
            _dirty = true;
          }),
          onRemove: (row) {
            final id = row['id'];
            if (id is String) (f.k == 'graft_list' ? c.removedGrafts : c.removedInr).add(id);
          },
        );
      default:
        if (Fields.peopleKeys.contains(f.k)) {
          return Autocomplete<String>(
            key: key,
            initialValue: TextEditingValue(text: v?.toString() ?? ''),
            optionsBuilder: (t) => _people.where((p) => p.toLowerCase().contains(t.text.toLowerCase())),
            onSelected: (x) => _edit(f.k, x),
            fieldViewBuilder: (context, ctrl, focus, onSubmit) => TextFormField(
              controller: ctrl,
              focusNode: focus,
              decoration: _deco(f),
              onChanged: (x) => _edit(f.k, x),
            ),
          );
        }
        return TextFormField(
          key: key,
          initialValue: v?.toString() ?? '',
          maxLines: f.type == 'ta' ? 3 : 1,
          keyboardType: f.type == 'n' ? const TextInputType.numberWithOptions(decimal: true, signed: true) : TextInputType.text,
          decoration: _deco(f),
          onChanged: (x) {
            if (f.type == 'n') {
              _edit(f.k, x.trim().isEmpty ? null : num.tryParse(x.trim()));
            } else {
              _edit(f.k, x);
            }
          },
        );
    }
  }
}

class _DateField extends StatelessWidget {
  final String label;
  final String? value;
  final InputDecoration decoration;
  final ValueChanged<String?> onChanged;
  const _DateField({super.key, required this.label, required this.value, required this.decoration, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final now = DateTime.now();
        final init = DateTime.tryParse(value ?? '') ?? now;
        final d = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(1990), lastDate: DateTime(now.year + 2));
        if (d != null) {
          onChanged('${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
        }
      },
      child: InputDecorator(
        decoration: decoration.copyWith(
          suffixIcon: value == null
              ? const Icon(Icons.calendar_today_outlined, size: 18)
              : IconButton(icon: const Icon(Icons.clear, size: 18), onPressed: () => onChanged(null)),
        ),
        child: Text(value == null ? 'Tap to choose' : niceDate(value), style: TextStyle(color: value == null ? Colors.black38 : null)),
      ),
    );
  }
}

/// Editable table for grafts or INR readings.
class _ListEditor extends StatefulWidget {
  final FieldDef field;
  final List<Map<String, dynamic>> rows;
  final bool isAi;
  final VoidCallback onChanged;
  final void Function(Map<String, dynamic> row) onRemove;
  const _ListEditor({super.key, required this.field, required this.rows, required this.isAi, required this.onChanged, required this.onRemove});
  @override
  State<_ListEditor> createState() => _ListEditorState();
}

class _ListEditorState extends State<_ListEditor> {
  @override
  Widget build(BuildContext context) {
    final cols = widget.field.cols ?? const <FieldCol>[];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.isAi ? aiFill : const Color(0xFFF7FAF9),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: widget.isAi ? aiPurple.withValues(alpha: 0.4) : const Color(0xFFDDE3E8)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(widget.field.label, style: const TextStyle(fontWeight: FontWeight.w600))),
          if (widget.isAi) const Icon(Icons.auto_awesome, color: aiPurple, size: 18),
          Text('  ${widget.rows.length} row${widget.rows.length == 1 ? '' : 's'}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
        ]),
        const SizedBox(height: 8),
        ...widget.rows.asMap().entries.map((e) {
          final i = e.key;
          final row = e.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ...cols.map((col) => Expanded(
                    child: Padding(padding: const EdgeInsets.only(right: 6), child: _cell(col, row, i)),
                  )),
              IconButton(
                icon: const Icon(Icons.delete_outline, color: heart),
                tooltip: 'Remove row',
                onPressed: () {
                  widget.onRemove(row);
                  setState(() => widget.rows.removeAt(i));
                  widget.onChanged();
                },
              ),
            ]),
          );
        }),
        OutlinedButton.icon(
          onPressed: () {
            setState(() => widget.rows.add(<String, dynamic>{}));
            widget.onChanged();
          },
          icon: const Icon(Icons.add),
          label: const Text('Add row'),
        ),
      ]),
    );
  }

  Widget _cell(FieldCol col, Map<String, dynamic> row, int i) {
    final v = row[col.k];
    final key = ValueKey('${widget.field.k}-$i-${col.k}-${widget.rows.length}');
    if (col.type == 's') {
      final opts = col.opts ?? const <String>[];
      return DropdownButtonFormField<String>(
        key: key,
        initialValue: v != null && opts.contains(v.toString()) ? v.toString() : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: col.label),
        items: opts.map((o) => DropdownMenuItem(value: o, child: Text(o, overflow: TextOverflow.ellipsis))).toList(),
        onChanged: (x) {
          row[col.k] = x;
          widget.onChanged();
        },
      );
    }
    if (col.type == 'd') {
      return _DateField(
        key: key,
        label: col.label,
        value: v?.toString(),
        decoration: InputDecoration(labelText: col.label),
        onChanged: (x) {
          setState(() => row[col.k] = x);
          widget.onChanged();
        },
      );
    }
    return TextFormField(
      key: key,
      initialValue: v?.toString() ?? '',
      keyboardType: col.type == 'n' ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      decoration: InputDecoration(labelText: col.label),
      onChanged: (x) {
        row[col.k] = col.type == 'n' ? num.tryParse(x.trim()) : (x.trim().isEmpty ? null : x);
        widget.onChanged();
      },
    );
  }
}

/// Lets the user choose which photo values replace values already saved.
class _ConflictDialog extends StatefulWidget {
  final CaseData c;
  final ScanResult r;
  final List<String> keys;
  const _ConflictDialog({required this.c, required this.r, required this.keys});
  @override
  State<_ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<_ConflictDialog> {
  final Set<String> _replace = {};
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Photos show different values'),
      content: SizedBox(
        width: 520,
        child: ListView(shrinkWrap: true, children: [
          const Text('Nothing is replaced unless you tick it.', style: TextStyle(color: Colors.black54)),
          ...widget.keys.map((k) => CheckboxListTile(
                value: _replace.contains(k),
                onChanged: (on) => setState(() => on == true ? _replace.add(k) : _replace.remove(k)),
                title: Text(Fields.byKey[k]?.label ?? k),
                subtitle: Text('Saved: ${widget.c.get(k)}   →   Photo: ${widget.r.fields[k]}'),
              )),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, <String>{}), child: const Text('Keep saved values')),
        FilledButton(onPressed: () => Navigator.pop(context, _replace), child: Text('Replace ${_replace.length}')),
      ],
    );
  }
}
