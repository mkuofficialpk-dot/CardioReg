// One page, full screen: pinch to zoom, swipe to the next, change its look, retake, rotate, move, delete.
// Design v4 screens 25 and 26.

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/look.dart';
import '../model/writing.dart';
import '../session/capture_controller.dart';
import 'add_flow.dart';
import 'copy.dart';
import 'kit/capture_theme.dart';
import 'sheets.dart';
import 'widgets.dart';

class PageScreen extends StatefulWidget {
  const PageScreen({super.key, required this.controller, required this.section, required this.initialId});
  final CaptureController controller;
  final CaptureSection section;
  final String initialId;

  @override
  State<PageScreen> createState() => _PageScreenState();
}

class _PageScreenState extends State<PageScreen> {
  CaptureController get c => widget.controller;
  late String _currentId = widget.initialId;
  late final PageController _pager =
      PageController(initialPage: _indexOf(c.pagesIn(widget.section), widget.initialId));

  static int _indexOf(List<CapturePage> pages, String id) {
    final i = pages.indexWhere((p) => p.id == id);
    return i < 0 ? 0 : i;
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _snack(String text, {VoidCallback? undo, void Function(bool undone)? closed}) {
    var undone = false;
    final bar = ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar();
    bar
        .showSnackBar(SnackBar(
          content: Text(text),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: 'Undo',
                  textColor: const Color(0xFF9DB7FF),
                  onPressed: () {
                    undone = true;
                    undo();
                  }),
        ))
        .closed
        .then((_) => closed?.call(undone));
  }

  Future<void> _setLook(CapturePage p, Look look) async {
    final before = await c.setPageLook(p.id, look);
    if (before == null || !mounted) return;
    _snack('Look changed to ${look.title}, saved', undo: () => c.restorePageLook(p.id, before));
  }

  Future<void> _setWriting(CapturePage p, Writing writing) async {
    final before = await c.setWriting(p.id, writing);
    if (!mounted) return;
    _snack('Page ${p.position + 1} set to ${Copy.writing(writing).toLowerCase()}',
        undo: () => c.setWriting(p.id, before));
  }

  /// The page to show after [p] leaves this section: the next one, or the one before if it was last.
  String? _neighbour(CapturePage p) {
    final pages = widget.controller.pagesIn(widget.section);
    final i = _indexOf(pages, p.id);
    if (pages.length < 2) return null;
    return pages[i == pages.length - 1 ? i - 1 : i + 1].id;
  }

  void _show(String? id) {
    if (id == null || !mounted) return;
    setState(() => _currentId = id);
    final i = _indexOf(c.pagesIn(widget.section), id);
    if (_pager.hasClients) _pager.jumpToPage(i);
  }

  Future<void> _move(CapturePage p) async {
    final target = await moveTo(
      context,
      title: 'Move page ${p.position + 1} to',
      from: widget.section,
      counts: {for (final s in CaptureSection.values) s: c.pagesIn(s).length},
    );
    if (target == null || !mounted) return;
    final next = _neighbour(p);
    final before = await c.move({p.id}, target);
    if (!mounted) return;
    _show(next);
    _snack('Page moved to ${target.title}', undo: () => c.undoMove(before));
    if (c.pagesIn(widget.section).isEmpty) Navigator.of(context).pop();
  }

  Future<void> _delete(CapturePage p) async {
    final next = _neighbour(p);
    final removed = await c.remove({p.id});
    if (!mounted || removed.isEmpty) return;
    _show(next);
    _snack('Page ${p.position + 1} deleted', undo: () => c.undoRemove(removed), closed: (undone) {
      if (!undone) c.commitRemove(removed);
    });
    if (c.pagesIn(widget.section).isEmpty) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final pages = c.pagesIn(widget.section);
            if (pages.isEmpty) return const Scaffold(backgroundColor: C.nav);
            final index = _indexOf(pages, _currentId);
            final page = pages[index];
            return Scaffold(
              backgroundColor: C.nav,
              appBar: AppBar(
                backgroundColor: C.nav,
                foregroundColor: Colors.white,
                surfaceTintColor: Colors.transparent,
                titleSpacing: 0,
                title: Text('Page ${index + 1} of ${pages.length}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white)),
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('Done'),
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
                      onPageChanged: (i) => setState(() => _currentId = pages[i].id),
                      itemBuilder: (_, i) => InteractiveViewer(
                        maxScale: 6,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          child: Center(
                            child: PageThumb(controller: c, pageId: pages[i].id, width: 1600, fit: BoxFit.contain),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (c.canSetWriting(page))
                    if (c.writingOf(page) case final writing?)
                      _WritingRow(writing: writing, onChange: () => _setWriting(page, writing.other)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<Look>(
                        showSelectedIcon: false,
                        style: SegmentedButton.styleFrom(
                          backgroundColor: const Color(0x1FFFFFFF),
                          foregroundColor: const Color(0xCCFFFFFF),
                          selectedBackgroundColor: Colors.white,
                          selectedForegroundColor: C.ink,
                          side: BorderSide.none,
                          minimumSize: const Size(0, 48),
                        ),
                        segments: [
                          for (final l in Look.values)
                            ButtonSegment(value: l, label: Text(l == Look.blackWhite ? 'B&W' : l.title.split(' ').first)),
                        ],
                        selected: {page.look},
                        onSelectionChanged: (v) => _setLook(page, v.first),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: Row(children: [
                      _Tool(Icons.replay, 'Retake', () => AddFlow(context, c, widget.section).retake(page.id)),
                      _Tool(Icons.rotate_right, 'Rotate', () => c.rotatePage(page.id)),
                      _Tool(Icons.drive_file_move_outline, 'Move to…', () => _move(page)),
                      _Tool(Icons.delete_outline, 'Delete', () => _delete(page), color: const Color(0xFFFF8A80)),
                    ]),
                  ),
                ]),
              ),
            );
          },
        ),
      );
}

/// How the page is written, and one tap to correct it.
class _WritingRow extends StatelessWidget {
  const _WritingRow({required this.writing, required this.onChange});
  final Writing writing;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          // Wraps instead of cutting words off when the tablet's text size is large.
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
            Text(Copy.writing(writing), style: const TextStyle(fontSize: 14, color: Color(0xCCFFFFFF))),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 48)),
              onPressed: onChange,
              child: Text('Change to ${Copy.writing(writing.other).toLowerCase()}'),
            ),
          ]),
        ),
      );
}

class _Tool extends StatelessWidget {
  const _Tool(this.icon, this.label, this.onTap, {this.color = Colors.white});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: color),
              const SizedBox(height: 4),
              Text(label, style: TextStyle(fontSize: 12, color: color)),
            ]),
          ),
        ),
      );
}
