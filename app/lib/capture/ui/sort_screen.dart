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
              appBar: AppBar(
                backgroundColor: C.bg,
                surfaceTintColor: Colors.transparent,
                titleSpacing: 0,
                leading: IconButton(
                    tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop()),
                title: TitleWithSub('Sort pages', sub),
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

  Widget _grid(List<CapturePage> pages) => CustomScrollView(slivers: [
        if (_moved == 0 && _selected.isEmpty)
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
            sliver: SliverToBoxAdapter(
              child: Text(
                'Select the pages of one kind, then move them to their section. What you leave stays in Not sure.',
                style: TextStyle(fontSize: 14, color: C.ink2, height: 1.45),
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          sliver: SliverLayoutBuilder(builder: (context, cons) {
            final columns = (cons.crossAxisExtent / 120).floor().clamp(3, 8).toInt();
            return SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.62,
              ),
              delegate: SliverChildBuilderDelegate((context, i) {
                final p = pages[i];
                return _Tile(
                  controller: c,
                  page: p,
                  selected: _selected.contains(p.id),
                  onTap: () => _toggle(p.id),
                  onLongPress: () => _preview(pages, i),
                );
              }, childCount: pages.length),
            );
          }),
        ),
      ]);

  Widget _bottom(List<CapturePage> pages) {
    if (_selected.isNotEmpty) {
      return BottomActions(children: [
        FilledButton.icon(
          onPressed: _move,
          icon: const Icon(Icons.drive_file_move_outline),
          label: Text('Move ${_selected.length} to…'),
        ),
        const SizedBox(height: 4),
        TextButton(onPressed: () => setState(_selected.clear), child: const Text('Clear selection')),
      ]);
    }
    return BottomActions(children: [
      if (pages.isEmpty)
        FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))
      else if (_moved > 0)
        TonalButton(label: 'Done', onPressed: () => Navigator.of(context).pop())
      else
        const FilledButton(onPressed: null, child: Text('Select pages to move them')),
      if (pages.isNotEmpty) ...[
        const SizedBox(height: 4),
        TextButton(onPressed: _suggest, child: const Text('Suggest sections, free, on this tablet')),
      ],
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.controller,
    required this.page,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final CaptureController controller;
  final CapturePage page;
  final bool selected;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Page ${page.position + 1}',
        selected: selected,
        button: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Material(
              color: C.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(CaptureTokens.rChip),
                side: selected ? const BorderSide(color: C.blue, width: 3) : const BorderSide(color: C.border),
              ),
              child: InkWell(
                onTap: onTap,
                onLongPress: onLongPress,
                child: Stack(fit: StackFit.expand, children: [
                  Padding(padding: const EdgeInsets.all(4), child: PageThumb(controller: controller, pageId: page.id, width: 300)),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Icon(selected ? Icons.check_circle : Icons.radio_button_unchecked,
                        size: 26, color: selected ? C.blue : C.ink3),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text('${page.position + 1}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.ink2)),
        ]),
      );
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
          backgroundColor: C.nav,
          appBar: AppBar(
            backgroundColor: C.nav,
            foregroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            titleSpacing: 0,
            leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: _close),
            title: Text('Page ${pages[_index].position + 1} of ${pages.length}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: isSelected
                    ? FilledButton.icon(
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                        onPressed: () => setState(() => _selected.remove(id)),
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('Selected'),
                      )
                    : FilledButton(
                        style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            backgroundColor: const Color(0x33FFFFFF),
                            foregroundColor: Colors.white),
                        onPressed: () => setState(() => _selected.add(id)),
                        child: const Text('Select'),
                      ),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(children: [
              Expanded(
                child: PageView.builder(
                  controller: _pager,
                  itemCount: pages.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (_, i) => InteractiveViewer(
                    maxScale: 6,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: PageThumb(
                            controller: widget.controller, pageId: pages[i].id, width: 1600, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.zoom_in, size: 16, color: C.navInk),
                  SizedBox(width: 6),
                  Text('Pinch to zoom, swipe for the next page', style: TextStyle(fontSize: 13, color: C.navInk)),
                ]),
              ),
              Row(children: [
                IconButton(
                  tooltip: 'Previous page',
                  color: Colors.white,
                  onPressed: _index > 0 ? () => _go(-1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Center(
                    child: Text('${_index + 1} / ${pages.length}',
                        style: const TextStyle(fontSize: 13, color: C.navInk)),
                  ),
                ),
                IconButton(
                  tooltip: 'Next page',
                  color: Colors.white,
                  onPressed: _index < pages.length - 1 ? () => _go(1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ]),
              if (_selected.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _close(move: true),
                      icon: const Icon(Icons.drive_file_move_outline),
                      label: Text('Move ${_selected.length} to…'),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
