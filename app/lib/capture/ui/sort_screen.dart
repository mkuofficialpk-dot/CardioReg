// Sort pages: move pages from Not sure (usually one mixed PDF) to their sections, several at a time.
// Tap selects (like Android's photo picker); press and hold opens the page full-screen.
// Design v4 screens 27-31.

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../session/capture_controller.dart';
import 'copy.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';
import 'sheets.dart';
import 'suggest_screen.dart';
import 'viewer.dart';
import 'widgets.dart';

class SortScreen extends StatefulWidget {
  const SortScreen({super.key, required this.controller, this.section = CaptureSection.notSure});
  final CaptureController controller;
  final CaptureSection section;

  static Future<void> open(BuildContext context, CaptureController c) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SortScreen(controller: c)));

  @override
  State<SortScreen> createState() => _SortScreenState();
}

class _SortScreenState extends State<SortScreen> {
  CaptureController get c => widget.controller;
  final Set<String> _selected = {};
  int _moved = 0;

  void _toggle(String id) => setState(() => _selected.contains(id) ? _selected.remove(id) : _selected.add(id));

  Future<void> _move() async {
    final ids = {..._selected};
    final target = await moveTo(
      context,
      title: ids.length == 1 ? 'Move 1 page to' : 'Move ${ids.length} pages to',
      from: widget.section,
      counts: {for (final s in CaptureSection.values) s: c.pagesIn(s).length},
    );
    if (target == null || !mounted) return;
    final before = await c.move(ids, target);
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _moved += before.length;
    });
    final left = c.pagesIn(widget.section).length;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('${Copy.pages(before.length)} moved to ${target.title}, $left left'),
        action: SnackBarAction(
          label: 'Undo',
          textColor: const Color(0xFF9DB7FF),
          onPressed: () {
            c.undoMove(before);
            if (mounted) setState(() => _moved -= before.length);
          },
        ),
      ));
  }

  Future<void> _preview(List<CapturePage> pages, int index) async {
    // Full screen, like the page viewer.
    final result = await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<_PreviewResult>(
      builder: (_) => _SortPreview(controller: c, pages: pages, initial: index, selected: {..._selected}),
    ));
    if (result == null || !mounted) return;
    setState(() => _selected
      ..clear()
      ..addAll(result.selected));
    if (result.move && _selected.isNotEmpty) await _move();
  }

  Future<void> _suggest() async {
    final moved = await Navigator.of(context).push(
        MaterialPageRoute<int>(builder: (_) => SuggestScreen(controller: c, section: widget.section)));
    if (moved != null && moved > 0 && mounted) setState(() => _moved += moved);
  }

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final pages = c.pagesIn(widget.section);
            _selected.removeWhere((id) => !pages.any((p) => p.id == id));
            final String sub;
            if (_selected.isNotEmpty) {
              sub = '${_selected.length} selected, ${pages.length} left';
            } else if (_moved > 0) {
              sub = pages.isEmpty ? 'All sorted' : '${pages.length} left';
            } else {
              sub = '${widget.section.title}, ${Copy.pages(pages.length)}';
            }
            return Scaffold(
              backgroundColor: C.bg,
              appBar: CaptureBar(
                leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop()),
                title: 'Sort pages',
                sub: sub,
              ),
              body: SafeArea(bottom: false, child: pages.isEmpty ? _empty() : _grid(pages)),
              bottomNavigationBar: _bottom(pages),
            );
          },
        ),
      );

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.check_circle_outline, size: 48, color: C.green),
            const SizedBox(height: 12),
            Text('${widget.section.title} is empty',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
            const SizedBox(height: 6),
            const Text('Every page is in its section.', style: TextStyle(fontSize: 14, color: C.ink3)),
          ]),
        ),
      );

  Widget _grid(List<CapturePage> pages) => LayoutBuilder(builder: (context, box) {
        final side = sideOf(box.maxWidth);
        final width = box.maxWidth - 2 * side;
        final columns = side > 16 ? (width / 200).floor().clamp(3, 6) : 3;
        return CustomScrollView(slivers: [
          if (_moved == 0 && _selected.isEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side + 2, 4, side + 2, 14),
              sliver: const SliverToBoxAdapter(
                child: Text(
                  'Select the pages of one kind, then move them to their section. What you leave stays in Not sure.',
                  style: TextStyle(fontSize: 14.5, color: C.ink2, height: 1.45),
                ),
              ),
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side + 3, 4, side + 3, listEnd),
            sliver: SliverGrid(
              gridDelegate: pageGrid(width - 6, columns: columns, line: 30, gap: side > 16 ? 16 : 18),
              delegate: SliverChildBuilderDelegate((context, i) {
                final p = pages[i];
                final on = _selected.contains(p.id);
                return Semantics(
                  label: 'Page ${p.position + 1}',
                  selected: on,
                  button: true,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: PageSheet(
                          controller: c, page: p, selected: on, onTap: () => _toggle(p.id), onLongPress: () => _preview(pages, i)),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 6, top: 6),
                      child: Text('${p.position + 1}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: C.ink2, height: 1.2)),
                    ),
                  ]),
                );
              }, childCount: pages.length),
            ),
          ),
        ]);
      });

  Widget _bottom(List<CapturePage> pages) {
    if (_selected.isNotEmpty) {
      return BottomActions(children: [
        FilledButton.icon(
          onPressed: _move,
          icon: const Icon(Icons.drive_file_move_outline, size: 20),
          label: Text('Move ${_selected.length} to…'),
        ),
        _quiet('Clear selection', () => setState(_selected.clear)),
      ]);
    }
    return BottomActions(children: [
      if (pages.isEmpty)
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))
      else if (_moved > 0)
        SoftButton(label: 'Done', onPressed: () => Navigator.of(context).pop())
      else
        const FilledButton(onPressed: null, child: Text('Select pages to move them')),
      if (pages.isNotEmpty) _quiet('Suggest sections, free, on this tablet', _suggest),
    ]);
  }

  Widget _quiet(String text, VoidCallback onTap) => TextButton(onPressed: onTap, child: Text(text, textAlign: TextAlign.center));
}

class _PreviewResult {
  const _PreviewResult(this.selected, {this.move = false});
  final Set<String> selected;
  final bool move;
}

/// Screen 29: a page full-screen while sorting; select it, swipe to the next.
class _SortPreview extends StatefulWidget {
  const _SortPreview({required this.controller, required this.pages, required this.initial, required this.selected});
  final CaptureController controller;
  final List<CapturePage> pages;
  final int initial;
  final Set<String> selected;

  @override
  State<_SortPreview> createState() => _SortPreviewState();
}

class _SortPreviewState extends State<_SortPreview> {
  late final PageController _pager = PageController(initialPage: widget.initial);
  late int _index = widget.initial;
  late final Set<String> _selected = widget.selected;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _close({bool move = false}) => Navigator.of(context).pop(_PreviewResult(_selected, move: move));

  void _go(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= widget.pages.length) return;
    _pager.animateToPage(next, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final pages = widget.pages;
    final id = pages[_index].id;
    final isSelected = _selected.contains(id);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: CaptureTheme(
        child: Scaffold(
          backgroundColor: CaptureTokens.viewer,
          appBar: ViewerBar(
            leading: IconButton(
                style: IconButton.styleFrom(foregroundColor: Colors.white), tooltip: 'Close', icon: const Icon(Icons.close), onPressed: _close),
            title: 'Page ${pages[_index].position + 1} of ${pages.length}',
            action: isSelected
                ? FilledButton.icon(
                    style: ViewerBar.actionStyle,
                    onPressed: () => setState(() => _selected.remove(id)),
                    icon: const Icon(Icons.check),
                    label: const Text('Selected'),
                  )
                : OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      backgroundColor: Colors.transparent,
                      foregroundColor: const Color(0xFFC7D7FE),
                      side: const BorderSide(color: CaptureTokens.darkBar, width: 1.5),
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    onPressed: () => setState(() => _selected.add(id)),
                    child: const Text('Select'),
                  ),
          ),
          body: SafeArea(
            child: Column(children: [
              Expanded(
                child: PagePager(
                    controller: widget.controller, pager: _pager, pages: pages, onPage: (i) => setState(() => _index = i)),
              ),
              const ZoomHint('Pinch to zoom, swipe for the next page'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(children: [
                  _arrow(Icons.chevron_left, 'Previous page', _index > 0 ? () => _go(-1) : null),
                  Expanded(child: Center(child: _place(pages.length))),
                  _arrow(Icons.chevron_right, 'Next page', _index < pages.length - 1 ? () => _go(1) : null),
                ]),
              ),
              if (_selected.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () => _close(move: true),
                        icon: const Icon(Icons.drive_file_move_outline, size: 20),
                        label: Text('Move ${_selected.length} to…'),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _arrow(IconData icon, String tip, VoidCallback? onTap) => IconButton(
        tooltip: tip,
        style: IconButton.styleFrom(foregroundColor: Colors.white, disabledForegroundColor: const Color(0x55FFFFFF)),
        onPressed: onTap,
        icon: Icon(icon, size: 30),
      );

  /// Dots for a few pages; with many, the number says more.
  Widget _place(int count) => count > 9
      ? Text('${_index + 1} / $count', style: const TextStyle(fontSize: 14, color: C.navInk))
      : ExcludeSemantics(
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
            for (var i = 0; i < count; i++)
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _index ? Colors.white : null,
                  border: Border.all(color: i == _index ? Colors.white : C.navInk, width: 2),
                ),
              ),
          ]),
        );
}
