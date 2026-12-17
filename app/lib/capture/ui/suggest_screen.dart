// Suggest sections: reads the printed headings of the pages on this tablet (free, offline) and suggests where
// each group belongs. Nothing moves until the user taps Move. Design v4 screen 32.
// Returns the number of pages moved.

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../processing/heading_reader.dart';
import '../processing/section_suggester.dart';
import '../session/capture_controller.dart';
import 'copy.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';
import 'widgets.dart';

class SuggestScreen extends StatefulWidget {
  const SuggestScreen({super.key, required this.controller, required this.section});
  final CaptureController controller;
  final CaptureSection section;

  @override
  State<SuggestScreen> createState() => _SuggestScreenState();
}

class _SuggestScreenState extends State<SuggestScreen> {
  CaptureController get c => widget.controller;

  /// Page numbers as they were when reading started, so the list stays readable while pages move.
  final Map<String, int> _number = {};
  final Map<CaptureSection, List<String>> _groups = {};
  final List<String> _none = [];
  int _handwritten = 0;
  int _done = 0, _total = 0, _moved = 0;
  bool _reading = true;
  String? _failed;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final pages = c.pagesIn(widget.section);
    _total = pages.length;
    for (final p in pages) {
      _number[p.id] = p.position + 1;
    }
    HeadingReader? reader;
    try {
      reader = HeadingReader();
      const suggester = SectionSuggester();
      for (final CapturePage p in pages) {
        if (!mounted) return;
        final bytes = await c.lookBytes(p.id);
        final s = bytes == null ? const Suggestion(null) : suggester.suggest(await reader.read(bytes));
        if (s.section != null && s.section != widget.section) {
          (_groups[s.section!] ??= []).add(p.id);
        } else {
          _none.add(p.id);
          if (s.handwritten) _handwritten++;
        }
        if (mounted) setState(() => _done++);
      }
    } catch (e) {
      debugPrint('Capture: suggestions failed: $e');
      _failed = 'Suggestions are not available on this tablet right now. You can still sort the pages yourself.';
    } finally {
      await reader?.close();
    }
    if (mounted) setState(() => _reading = false);
  }

  String _list(List<String> ids) {
    final n = [for (final id in ids) _number[id]!]..sort();
    return '${n.length == 1 ? 'Page' : 'Pages'} ${n.join(', ')}';
  }

  Future<void> _moveGroup(CaptureSection s) async {
    final ids = _groups.remove(s);
    if (ids == null) return;
    await c.move(ids.toSet(), s);
    if (mounted) setState(() => _moved += ids.length);
  }

  Future<void> _moveAll() async {
    for (final s in [..._groups.keys]) {
      await _moveGroup(s);
    }
    if (mounted) Navigator.of(context).pop(_moved);
  }

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) Navigator.of(context).pop(_moved);
          },
          child: Scaffold(
            backgroundColor: C.bg,
            appBar: AppBar(
              backgroundColor: C.bg,
              surfaceTintColor: Colors.transparent,
              titleSpacing: 0,
              leading: IconButton(
                  tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop(_moved)),
              title: TitleWithSub('Sort pages', _reading ? 'Reading headings' : 'Suggestions for ${Copy.pages(_total)}'),
            ),
            body: SafeArea(bottom: false, child: _reading ? _progress() : _results()),
            bottomNavigationBar: _reading || _failed != null
                ? null
                : BottomActions(children: [
                    FilledButton(onPressed: _groups.isEmpty ? null : _moveAll, child: const Text('Move all suggested')),
                    const SizedBox(height: 8),
                    const Text('Nothing moves until you tap Move',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.ink3)),
                  ]),
          ),
        ),
      );

  Widget _progress() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Reading the printed headings, page ${_done < _total ? _done + 1 : _total} of $_total',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: _total == 0 ? null : _done / _total,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
            backgroundColor: C.track,
          ),
          const SizedBox(height: 10),
          const Text('On this tablet, free. Nothing is sent anywhere.', style: TextStyle(fontSize: 13, color: C.ink3)),
        ]),
      );

  Widget _results() {
    if (_failed != null) {
      return Padding(
          padding: const EdgeInsets.all(16), child: Text(_failed!, style: const TextStyle(fontSize: 15, color: C.ink2)));
    }
    final rows = <Widget>[
      for (final e in _groups.entries)
        _Row(
          color: SectionStyle.of(e.key).color,
          title: e.key.title,
          sub: _list(e.value),
          action: TonalButton(label: 'Move', onPressed: () => _moveGroup(e.key)),
        ),
      if (_none.isNotEmpty)
        _Row(
          color: C.ink4,
          title: 'No suggestion',
          sub: '${_list(_none)}${_handwritten > 0 ? ', handwritten' : ''}',
        ),
    ];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
      const Text(
        'Suggested from the printed headings, on this tablet. Handwritten pages are left for you.',
        style: TextStyle(fontSize: 14, color: C.ink2, height: 1.45),
      ),
      const SizedBox(height: 12),
      if (_groups.isEmpty && _moved > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('${Copy.pages(_moved)} moved.', style: const TextStyle(fontSize: 14, color: C.greenInk)),
        ),
      ClipRRect(
        borderRadius: BorderRadius.circular(CaptureTokens.rCard),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, color: C.divider),
            rows[i],
          ],
        ]),
      ),
    ]);
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.color, required this.title, required this.sub, this.action});
  final Color color;
  final String title, sub;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
        color: C.surface,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Row(children: [
          Container(width: 4, height: 40, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: C.ink)),
              const SizedBox(height: 2),
              Text(sub, style: const TextStyle(fontSize: 13, color: C.ink3)),
            ]),
          ),
          if (action != null) SizedBox(width: 96, child: action),
        ]),
      );
}
