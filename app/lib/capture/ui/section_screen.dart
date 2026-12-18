// One section: its pages, adding more, checks, reorder, select, move, delete with undo.
// Design v4 screens 8, 15-24 and 21b.

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/quality.dart';
import '../model/section_read.dart';
import '../processing/measure.dart';
import '../session/capture_controller.dart';
import 'add_flow.dart';
import 'copy.dart';
import 'icu_values_screen.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';
import 'page_screen.dart';
import 'read_flow.dart';
import 'sheets.dart';
import 'sort_screen.dart';
import 'values_screen.dart';
import 'widgets.dart';

/// The screen a section opens on, where it stands: its values once read, otherwise its pages.
Widget sectionScreenFor(CaptureController c, CaptureSection s) {
  if (c.resultOf(s) == null) return SectionScreen(controller: c, section: s);
  if (s == CaptureSection.icu) return IcuValuesScreen(controller: c);
  return ValuesScreen(controller: c, section: s);
}

/// Opens a section as its own screen (phone layout).
Future<void> openSection(BuildContext context, CaptureController c, CaptureSection s) {
  final screen = sectionScreenFor(c, s);
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
}

class SectionScreen extends StatefulWidget {
  const SectionScreen({super.key, required this.controller, required this.section, this.showPages = false});
  final CaptureController controller;
  final CaptureSection section;

  /// Opened from a read section's values ("Pages, add or retake").
  final bool showPages;

  @override
  State<SectionScreen> createState() => _SectionScreenState();
}

class _SectionScreenState extends State<SectionScreen> {
  CaptureController get c => widget.controller;
  CaptureSection get section => widget.section;
  AddFlow get _add => AddFlow(context, c, section);

  /// Null when not selecting.
  Set<String>? _selected;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    c.addListener(_showMessage);
  }

  @override
  void dispose() {
    c.removeListener(_showMessage);
    super.dispose();
  }

  void _showMessage() {
    final m = c.message;
    if (m == null || !mounted) return;
    c.message = null;
    _snack(m);
  }

  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> _snack(String text, {VoidCallback? undo}) {
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    return messenger.showSnackBar(SnackBar(
      content: Text(text),
      action: undo == null ? null : SnackBarAction(label: 'Undo', textColor: const Color(0xFF9DB7FF), onPressed: undo),
    ));
  }

  bool get _newView => c.justAddedTo == section && (c.justAdded.isNotEmpty || c.progress != null);

  void _backToPages() {
    c.clearJustAdded();
    Navigator.of(context).pop();
  }

  // ------------------------------------------------------------------ actions

  Future<void> _delete(Set<String> ids) async {
    final numbers = _numbers(ids);
    setState(() => _selected = null);
    final removed = await c.remove(ids);
    if (!mounted || removed.isEmpty) return;
    var undone = false;
    final text = removed.length == 1 ? 'Page ${numbers.first} deleted' : '${removed.length} pages deleted';
    final bar = _snack(text, undo: () {
      undone = true;
      c.undoRemove(removed);
    });
    bar.closed.then((_) {
      if (!undone) c.commitRemove(removed);
    });
  }

  Future<void> _move(Set<String> ids) async {
    final numbers = _numbers(ids);
    final target = await moveTo(
      context,
      title: ids.length == 1 ? 'Move page ${numbers.first} to' : 'Move ${ids.length} pages to',
      from: section,
      counts: {for (final s in CaptureSection.values) s: c.pagesIn(s).length},
    );
    if (target == null || !mounted) return;
    setState(() => _selected = null);
    final before = await c.move(ids, target);
    if (!mounted) return;
    _snack('Moved ${Copy.pages(before.length)} to ${target.title}', undo: () => c.undoMove(before));
  }

  Future<void> _read() => readWithCheck(context, c, [section]);

  List<int> _numbers(Set<String> ids) => [
        for (final p in c.pagesIn(section))
          if (ids.contains(p.id)) p.position + 1,
      ];

  // The page viewer always covers the whole screen, also on tablets where this section sits beside the list.
  void _open(CapturePage p) => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      builder: (_) => PageScreen(controller: c, section: section, initialId: p.id)));

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final all = c.pagesIn(section);
            final shown = _newView ? all.where((p) => c.justAdded.contains(p.id)).toList() : all;
            return PopScope(
              canPop: _selected == null,
              onPopInvokedWithResult: (didPop, _) {
                if (didPop) {
                  if (c.justAddedTo == section) c.clearJustAdded();
                } else {
                  setState(() => _selected = null);
                }
              },
              child: Scaffold(
                backgroundColor: C.bg,
                appBar: _selected != null ? _selectionBar(all) : _appBar(all, shown),
                body: SafeArea(bottom: false, child: _body(all, shown)),
                bottomNavigationBar: _bottom(all, shown),
              ),
            );
          },
        ),
      );

  PreferredSizeWidget _appBar(List<CapturePage> all, List<CapturePage> shown) {
    final String sub;
    final progress = c.progress;
    final reading = c.progressOf(section);
    if (progress != null && c.justAddedTo == section) {
      sub = 'Adding ${progress.label}';
    } else if (c.stateOf(section) == ReadState.reading) {
      sub = reading == null ? 'Reading' : 'Reading, page ${(reading.$1 + 1).clamp(1, reading.$2)} of ${reading.$2}';
    } else if (c.stateOf(section) == ReadState.waiting) {
      sub = 'Waiting to be read';
    } else if (_newView) {
      sub = shown.length == 1 ? '1 new page' : '${shown.length} new pages';
    } else if (_dragging) {
      sub = 'Drag to reorder';
    } else if (all.isEmpty) {
      sub = 'No pages yet';
    } else {
      final checking = all.where((p) => p.quality.isPending).length;
      final blurry = all.where((p) => p.quality.issues.contains(QualityIssue.blurry)).length;
      final other = all.where((p) => !p.quality.isPending && p.quality.issues.isNotEmpty).length - blurry;
      sub = '${Copy.pages(all.length)}, ${checking > 0 ? 'checking' : blurry > 0 ? '$blurry blurry' : other > 0 ? '$other to look at' : 'all sharp'}';
    }
    return AppBar(
      backgroundColor: C.bg,
      surfaceTintColor: Colors.transparent,
      titleSpacing: 0,
      title: TitleWithSub(section.title, sub),
      actions: [
        if (all.isNotEmpty && !_newView)
          PopupMenuButton<String>(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              if (v == 'select') setState(() => _selected = {});
              if (v == 'sort') SortScreen.open(context, c);
              if (v == 'tips') photoTips(context);
            },
            itemBuilder: (_) => [
              if (section == CaptureSection.notSure)
                const PopupMenuItem(value: 'sort', height: 52, child: Text('Sort pages into sections')),
              const PopupMenuItem(value: 'select', height: 52, child: Text('Select pages')),
              const PopupMenuItem(value: 'tips', height: 52, child: Text('How to photograph pages')),
            ],
          ),
      ],
    );
  }

  PreferredSizeWidget _selectionBar(List<CapturePage> all) {
    final sel = _selected!;
    final everything = sel.length == all.length && all.isNotEmpty;
    return AppBar(
      backgroundColor: C.bg,
      surfaceTintColor: Colors.transparent,
      leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => setState(() => _selected = null)),
      title: Text('${sel.length} selected', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      actions: [
        IconButton(
          tooltip: everything ? 'Select none' : 'Select all',
          icon: Icon(everything ? Icons.remove_done : Icons.done_all),
          onPressed: () => setState(() => _selected = everything ? {} : {for (final p in all) p.id}),
        ),
      ],
    );
  }

  Widget _body(List<CapturePage> all, List<CapturePage> shown) {
    final progress = c.justAddedTo == section ? c.progress : null;
    if (all.isEmpty && progress == null) return _empty();
    return CustomScrollView(slivers: [
      if (!_newView)
        SliverPadding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), sliver: SliverToBoxAdapter(child: _lookRow())),
      if (progress != null)
        SliverPadding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), sliver: SliverToBoxAdapter(child: _progress(progress))),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        sliver: SliverLayoutBuilder(builder: (context, cons) {
          final columns = (cons.crossAxisExtent / 180).floor().clamp(2, 6).toInt();
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.66,
            ),
            delegate: SliverChildBuilderDelegate((context, i) => _cell(shown, i), childCount: shown.length),
          );
        }),
      ),
      if (_newView) SliverPadding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), sliver: _checks(all, shown)),
    ]);
  }

  Widget _empty() => ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        _lookRow(),
        const SizedBox(height: 40),
        const Center(child: _EmptyPages()),
        const SizedBox(height: 24),
        Text(Copy.emptyTitle(section),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
        const SizedBox(height: 8),
        Text(Copy.emptyBody(section),
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: C.ink3, height: 1.45)),
      ]);

  Widget _lookRow() {
    final look = c.defaultLook(section);
    return Material(
      color: C.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(CaptureTokens.rCard), side: const BorderSide(color: C.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(CaptureTokens.rCard),
        onTap: () async {
          final l = await pickLook(context, section, look);
          if (l != null && l != look) await c.setDefaultLook(section, l);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            const Icon(Icons.tune, size: 20, color: C.ink3),
            const SizedBox(width: 10),
            const Expanded(child: Text('Default look', style: TextStyle(fontSize: 14, color: C.ink2))),
            Text(look.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.blue)),
            const Icon(Icons.expand_more, color: C.blue),
          ]),
        ),
      ),
    );
  }

  Widget _progress(AddProgress p) {
    final total = p.total;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5)),
        const SizedBox(width: 10),
        Text(total == null ? 'Page ${p.done + 1}' : 'Page ${(p.done + 1).clamp(1, total)} of $total',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: C.ink)),
      ]),
      const SizedBox(height: 10),
      LinearProgressIndicator(
        value: total == null || total == 0 ? null : p.done / total,
        minHeight: 6,
        borderRadius: BorderRadius.circular(3),
        backgroundColor: C.track,
      ),
    ]);
  }

  Widget _cell(List<CapturePage> shown, int i) {
    final p = shown[i];
    final selecting = _selected != null;
    final card = PageCard(
      controller: c,
      page: p,
      number: p.position + 1,
      selected: selecting ? _selected!.contains(p.id) : null,
      onTap: () {
        if (selecting) {
          setState(() => _selected!.contains(p.id) ? _selected!.remove(p.id) : _selected!.add(p.id));
        } else {
          _open(p);
        }
      },
      onLongPress: _newView ? null : () => setState(() => (_selected ??= {}).add(p.id)),
      handle: selecting || _newView ? null : _handle(p),
    );
    if (selecting || _newView) return card;
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != p.id,
      onAcceptWithDetails: (d) {
        final from = shown.indexWhere((x) => x.id == d.data);
        if (from >= 0) c.reorder(section, from, i);
      },
      builder: (context, candidates, _) => candidates.isEmpty
          ? card
          : Container(
              decoration: BoxDecoration(
                color: C.blueSoft,
                borderRadius: BorderRadius.circular(CaptureTokens.rCard),
                border: Border.all(color: C.blue, width: 2),
              ),
            ),
    );
  }

  Widget _handle(CapturePage p) => LayoutBuilder(
        builder: (context, _) => Draggable<String>(
          data: p.id,
          onDragStarted: () => setState(() => _dragging = true),
          onDragEnd: (_) => setState(() => _dragging = false),
          feedback: Material(
            elevation: 8,
            borderRadius: BorderRadius.circular(CaptureTokens.rCard),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(width: 140, height: 190, child: PageThumb(controller: c, pageId: p.id)),
          ),
          child: Semantics(
            label: 'Drag to move page ${p.position + 1}',
            child: const SizedBox(
              width: 40,
              height: 36,
              child: Icon(Icons.drag_indicator, size: 20, color: C.ink4),
            ),
          ),
        ),
      );

  /// Under the new pages: what the check found (screens 16-20).
  Widget _checks(List<CapturePage> all, List<CapturePage> shown) {
    if (shown.isEmpty || shown.any((p) => p.quality.isPending)) {
      return const SliverToBoxAdapter(child: Text(Copy.checkingNote, style: TextStyle(fontSize: 13, color: C.ink3)));
    }
    final flagged = shown.where((p) => p.quality.issues.isNotEmpty).toList();
    if (flagged.isEmpty) {
      return SliverToBoxAdapter(
        child: Row(children: [
          const Icon(Icons.check_circle_outline, color: C.green, size: 20),
          const SizedBox(width: 8),
          Text(shown.length == 1 ? 'The page is sharp.' : 'All ${shown.length} pages are sharp.',
              style: const TextStyle(fontSize: 14, color: C.greenInk)),
        ]),
      );
    }
    return SliverList.separated(
      itemCount: flagged.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) => _banner(all, flagged[i]),
    );
  }

  Widget _banner(List<CapturePage> all, CapturePage p) {
    final n = p.position + 1;
    final issue = QualityIssue.values.firstWhere(p.quality.issues.contains);
    if (issue == QualityIssue.repeat) {
      final twin = all.where((o) => o.id != p.id && (o.hash ?? '').isNotEmpty && Measure.isRepeat(o.hash!, p.hash ?? ''));
      final other = twin.isEmpty ? null : twin.first.position + 1;
      return IssueBanner(
        title: other == null ? Copy.issueTitle(n, issue) : 'Page $n looks the same as page $other.',
        body: 'Two copies would be read twice.',
        action: 'Delete page $n',
        onAction: () => _delete({p.id}),
        keep: 'Keep both',
        onKeep: () => c.keepAsIs(p.id, issue),
      );
    }
    return IssueBanner(
      title: Copy.issueTitle(n, issue),
      body: issue.advice,
      action: 'Retake page $n',
      onAction: () => _add.retake(p.id),
      keep: 'Keep it',
      onKeep: () => c.keepAsIs(p.id, issue),
    );
  }

  Widget? _bottom(List<CapturePage> all, List<CapturePage> shown) {
    if (_selected != null) {
      final none = _selected!.isEmpty;
      return BottomActions(children: [
        Row(children: [
          Expanded(
            child: TonalButton(
                label: 'Move to…', icon: Icons.drive_file_move_outline, onPressed: none ? null : () => _move({..._selected!})),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: C.redSoft, foregroundColor: C.red),
              onPressed: none ? null : () => _delete({..._selected!}),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
            ),
          ),
        ]),
      ]);
    }
    if (_newView) {
      final done = c.progress == null && shown.every((p) => !p.quality.isPending);
      final clean = done && shown.every((p) => p.quality.issues.isEmpty);
      return BottomActions(children: [
        clean
            ? FilledButton(onPressed: _backToPages, child: const Text('Back to Pages'))
            : TonalButton(label: 'Back to Pages', onPressed: _backToPages),
      ]);
    }
    if (all.isEmpty) {
      return BottomActions(children: [
        SourceButtons(large: true, onCamera: _add.camera, onPhotos: _add.photos, onFiles: _add.files),
      ]);
    }
    final state = c.stateOf(section);
    final read = c.readOf(section);
    if (state == ReadState.reading || state == ReadState.waiting) {
      return BottomActions(children: [
        TonalButton(label: 'Cancel reading', onPressed: () => c.cancelRead(section)),
        const SizedBox(height: 8),
        const Text('You can leave this screen; reading goes on.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.ink3)),
      ]);
    }
    final fresh = c.newPagesIn(section);
    final Widget main;
    if (c.resultOf(section) != null && fresh.isEmpty) {
      main = FilledButton(
        onPressed: () {
          final Widget values = section == CaptureSection.icu
              ? IcuValuesScreen(controller: c)
              : ValuesScreen(controller: c, section: section);
          if (widget.showPages) {
            Navigator.of(context).pop();
          } else {
            Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => values));
          }
        },
        child: Text('Check ${c.valueCount(section)} values'),
      );
    } else if (fresh.isNotEmpty) {
      main = FilledButton(onPressed: _read, child: Text('Read ${fresh.length == 1 ? '1 new page' : '${fresh.length} new pages'}'));
    } else {
      main = FilledButton(onPressed: c.canRead ? _read : null, child: Text('Read ${Copy.pages(all.length)}'));
    }
    return BottomActions(children: [
      if (state == ReadState.failed) ...[
        Text(
          read?.failure == ReadFailure.offline
              ? 'Waiting for internet. Reading continues by itself.'
              : 'Couldn\'t read: ${read?.failureText ?? 'something went wrong'}.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: read?.failure == ReadFailure.offline ? C.ink3 : C.red),
        ),
        const SizedBox(height: 8),
      ],
      main,
      const SizedBox(height: 10),
      SourceButtons(onCamera: _add.camera, onPhotos: _add.photos, onFiles: _add.files),
    ]);
  }
}

/// Three empty page outlines (empty section).
class _EmptyPages extends StatelessWidget {
  const _EmptyPages();

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 170,
        height: 70,
        child: CustomPaint(painter: _DashedPages()),
      );
}

class _DashedPages extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = C.borderStrong
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    const w = 46.0, h = 60.0, gap = 16.0;
    for (var i = 0; i < 3; i++) {
      final dy = i == 1 ? 0.0 : 8.0;
      _dashedRect(canvas, Rect.fromLTWH(i * (w + gap), dy, w, h), paint);
    }
  }

  void _dashedRect(Canvas canvas, Rect r, Paint p) {
    const dash = 5.0, space = 4.0;
    void line(Offset a, Offset b) {
      final len = (b - a).distance;
      final dir = (b - a) / len;
      for (var d = 0.0; d < len; d += dash + space) {
        final end = d + dash > len ? len : d + dash;
        canvas.drawLine(a + dir * d, a + dir * end, p);
      }
    }

    line(r.topLeft, r.topRight);
    line(r.topRight, r.bottomRight);
    line(r.bottomRight, r.bottomLeft);
    line(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
