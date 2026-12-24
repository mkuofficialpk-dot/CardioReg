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
import 'kit/capture_tokens.dart';
import 'sheets.dart';
import 'viewer.dart';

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
            if (pages.isEmpty) return const Scaffold(backgroundColor: CaptureTokens.viewer);
            final index = _indexOf(pages, _currentId);
            final page = pages[index];
            return Scaffold(
              backgroundColor: CaptureTokens.viewer,
              appBar: ViewerBar(
                title: 'Page ${index + 1} of ${pages.length}',
                action: FilledButton.icon(
                  style: ViewerBar.actionStyle,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.check, size: 20),
                  label: const Text('Done'),
                ),
              ),
              body: Column(children: [
                Expanded(
                  child: PagePager(
                    controller: c,
                    pager: _pager,
                    pages: pages,
                    onPage: (i) => setState(() => _currentId = pages[i].id),
                  ),
                ),
                const ZoomHint('Pinch to zoom'),
                if (c.canSetWriting(page))
                  if (c.writingOf(page) case final writing?)
                    _WritingRow(writing: writing, onChange: () => _setWriting(page, writing.other)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 500),
                    child: KitSegments<Look>(
                      label: 'How the page looks',
                      dark: true,
                      choices: {for (final l in Look.values) l: l == Look.blackWhite ? 'B&W' : l.title.split(' ').first},
                      value: page.look,
                      onChanged: (l) {
                        if (l != page.look) _setLook(page, l);
                      },
                    ),
                  ),
                ),
                Material(
                  color: CaptureTokens.viewerBar,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                      child: Row(children: [
                        _Tool(Icons.replay, 'Retake', () => AddFlow(context, c, widget.section).retake(page.id)),
                        _Tool(Icons.rotate_right, 'Rotate', () => c.rotatePage(page.id)),
                        _Tool(Icons.drive_file_move_outline, 'Move to…', () => _move(page)),
                        _Tool(Icons.delete_outline, 'Delete', () => _delete(page), color: const Color(0xFFFDA29B)),
                      ]),
                    ),
                  ),
                ),
              ]),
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
        padding: const EdgeInsets.symmetric(horizontal: 16),
        // Wraps instead of cutting words off when the tablet's text size is large.
        child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 2, children: [
          Text(Copy.writing(writing), style: const TextStyle(fontSize: 14, color: C.navInk)),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: onChange,
            child: Text('Change to ${Copy.writing(writing.other).toLowerCase()}', style: const TextStyle(fontSize: 14)),
          ),
        ]),
      );
}

class _Tool extends StatelessWidget {
  const _Tool(this.icon, this.label, this.onTap, {this.color = const Color(0xFFE4E9F2)});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 26, color: color),
              const SizedBox(height: 6),
              Text(label, style: TextStyle(fontSize: 13, color: color)),
            ]),
          ),
        ),
      );
}
