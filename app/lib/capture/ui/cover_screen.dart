// Before pages are sent to an AI: what is blacked out on each of them. The tablet covers what it finds; here the user
// checks it, covers more by drawing over it, or uncovers something the reader needs.
//
// One finger draws, two fingers zoom and move. A tap on a cover takes it away.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../model/capture_page.dart';
import '../model/page_cover.dart';
import '../session/capture_controller.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';
import 'viewer.dart';

/// Pops with true when every page was agreed with.
class CoverScreen extends StatefulWidget {
  const CoverScreen({super.key, required this.controller, required this.pageIds});
  final CaptureController controller;
  final List<String> pageIds;

  @override
  State<CoverScreen> createState() => _CoverScreenState();
}

class _CoverScreenState extends State<CoverScreen> {
  CaptureController get c => widget.controller;
  int _at = 0;

  /// The covers as changed here, by page. A page not in here still has the ones the tablet found.
  final Map<String, List<CoverBox>> _changed = {};
  final List<(String, List<CoverBox>)> _undo = [];

  /// The page whose photo is on the screen. One that nobody could see can't be agreed with.
  String? _shown;

  String get _id => widget.pageIds[_at];
  List<CoverBox> _boxes(CapturePage p) => _changed[p.id] ?? p.cover?.boxes ?? const [];

  void _change(CapturePage p, List<CoverBox> boxes) => setState(() {
        _undo.add((p.id, _boxes(p)));
        _changed[p.id] = boxes;
      });

  void _undoLast() => setState(() {
        final (id, boxes) = _undo.removeLast();
        _changed[id] = boxes;
      });

  Future<void> _agree(CapturePage p) async {
    await c.setCover(p.id, _boxes(p));
    if (!mounted) return;
    if (_at + 1 == widget.pageIds.length) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _at++;
        _undo.clear();
      });
    }
  }

  void _back() => _at == 0
      ? Navigator.of(context).pop(false)
      : setState(() {
          _at--;
          _undo.clear();
        });

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final n = widget.pageIds.length;
            final page = c.page(_id);
            final ready = page?.cover != null;
            final seen = ready && _shown == _id;
            return Scaffold(
              backgroundColor: CaptureTokens.viewer,
              appBar: ViewerBar(
                title: n == 1 ? 'Check what is covered' : 'Check covers, ${_at + 1} of $n',
                leading: IconButton(
                  tooltip: _at == 0 ? 'Close' : 'Page before',
                  onPressed: _back,
                  icon: Icon(_at == 0 ? Icons.close : Icons.arrow_back),
                ),
                action: IconButton(
                  tooltip: 'Undo',
                  onPressed: _undo.isEmpty ? null : _undoLast,
                  disabledColor: const Color(0xFF5B6577),
                  color: Colors.white,
                  icon: const Icon(Icons.undo),
                ),
              ),
              body: SafeArea(
                top: false,
                child: Column(children: [
                  Expanded(
                    child: page == null
                        ? const SizedBox()
                        : !ready
                            ? const _Looking()
                            : CoverCanvas(
                                key: ValueKey('$_id-${c.lookVersion(_id)}'),
                                controller: c,
                                pageId: _id,
                                boxes: _boxes(page),
                                onShown: () => setState(() => _shown = page.id),
                                onChanged: (b) => _change(page, b),
                              ),
                  ),
                  _Words(boxes: page == null ? 0 : _boxes(page).length, ready: ready, nameFound: page?.cover?.nameFound ?? false),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 500),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: seen ? () => _agree(page!) : null,
                          child: Text(_at + 1 < n ? 'All covered, next page' : 'All covered, read ${n == 1 ? 'it' : 'them'}'),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            );
          },
        ),
      );
}

class _Looking extends StatelessWidget {
  const _Looking();

  @override
  Widget build(BuildContext context) => const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: Colors.white),
          SizedBox(height: 16),
          Text('Looking for names and numbers', style: TextStyle(fontSize: 14, color: C.navInk)),
        ]),
      );
}

/// What to look for, and a plain warning when the tablet didn't find a name.
class _Words extends StatelessWidget {
  const _Words({required this.boxes, required this.ready, required this.nameFound});
  final int boxes;
  final bool ready, nameFound;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (ready && !nameFound)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text('No name was found here. If one is written, cover it.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Color(0xFFFEC84B))),
              ),
            const Text('Name, father or husband, MR number, phone, CNIC and address must be black. Draw with one finger to cover more, tap a cover to remove it.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.4, color: C.navInk)),
          ]),
        ),
      );
}

/// The page with its covers.
class CoverCanvas extends StatefulWidget {
  const CoverCanvas({super.key, required this.controller, required this.pageId, required this.boxes, required this.onChanged, required this.onShown});
  final CaptureController controller;
  final String pageId;
  final List<CoverBox> boxes;
  final ValueChanged<List<CoverBox>> onChanged;
  final VoidCallback onShown;

  @override
  State<CoverCanvas> createState() => _CoverCanvasState();
}

class _CoverCanvasState extends State<CoverCanvas> {
  ui.Image? _page;
  bool _failed = false;

  double _zoom = 1;
  Offset _move = Offset.zero;

  /// Where a drawing started and where the finger is, on the page.
  Offset? _from, _to;
  double _zoomAtStart = 1;
  Offset _pageAtStart = Offset.zero;

  /// Smaller than this (in thousandths) is a slip, not a drawing.
  static const _smallest = 6.0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = await widget.controller.lookBytes(widget.pageId);
      if (bytes == null) throw const FormatException('no photo');
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) return frame.image.dispose();
      setState(() => _page = frame.image);
      widget.onShown();
    } catch (e) {
      debugPrint('Capture: a page could not be shown for covering: ${e.runtimeType}');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _page?.dispose();
    super.dispose();
  }

  /// Where the page is on the screen now.
  Rect _place(Size view) {
    final p = _page!;
    final fit = math.min((view.width - 32) / p.width, (view.height - 12) / p.height) * _zoom;
    return Rect.fromCenter(center: view.center(Offset.zero) + _move, width: p.width * fit, height: p.height * fit);
  }

  static Offset _onPage(Offset at, Rect page) => Offset((at.dx - page.left) * 1000 / page.width, (at.dy - page.top) * 1000 / page.height);

  void _start(ScaleStartDetails d, Size view) {
    _zoomAtStart = _zoom;
    _pageAtStart = _onPage(d.localFocalPoint, _place(view));
    setState(() => _from = _to = d.pointerCount == 1 ? _pageAtStart : null);
  }

  void _update(ScaleUpdateDetails d, Size view) => setState(() {
        if (d.pointerCount == 1) {
          if (_from != null) _to = _onPage(d.localFocalPoint, _place(view));
          return;
        }
        _from = _to = null;
        _zoom = (_zoomAtStart * d.scale).clamp(1, 6);
        // The part of the page under the fingers stays under them.
        final page = _place(view);
        final under = Offset(page.left + _pageAtStart.dx * page.width / 1000, page.top + _pageAtStart.dy * page.height / 1000);
        _move += d.localFocalPoint - under;
        final far = Offset(math.max(0, (page.width - view.width) / 2 + 16), math.max(0, (page.height - view.height) / 2 + 16));
        _move = Offset(_move.dx.clamp(-far.dx, far.dx), _move.dy.clamp(-far.dy, far.dy));
      });

  void _end(ScaleEndDetails _) {
    final from = _from, to = _to;
    setState(() => _from = _to = null);
    if (from == null || to == null) return;
    final b = CoverBox.between(from.dx, from.dy, to.dx, to.dy);
    if (b.width >= _smallest && b.height >= _smallest) widget.onChanged([...widget.boxes, b]);
  }

  void _tap(TapUpDetails d, Size view) {
    final at = _onPage(d.localPosition, _place(view));
    final hit = widget.boxes.where((b) => b.contains(at.dx, at.dy)).lastOrNull;
    if (hit != null) widget.onChanged([for (final b in widget.boxes) if (!identical(b, hit)) b]);
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const Center(child: Text('This page could not be opened.', style: TextStyle(color: C.navInk)));
    }
    if (_page == null) return const Center(child: CircularProgressIndicator(color: Colors.white));
    return LayoutBuilder(builder: (context, box) {
      final view = box.biggest;
      final from = _from, to = _to;
      return Semantics(
        label: 'The page, ${widget.boxes.length} parts covered',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (d) => _start(d, view),
          onScaleUpdate: (d) => _update(d, view),
          onScaleEnd: _end,
          onTapUp: (d) => _tap(d, view),
          child: ClipRect(
            child: CustomPaint(
              size: view,
              painter: _PagePainter(_page!, _place(view), widget.boxes, from == null || to == null ? null : CoverBox.between(from.dx, from.dy, to.dx, to.dy)),
            ),
          ),
        ),
      );
    });
  }
}

class _PagePainter extends CustomPainter {
  _PagePainter(this.page, this.place, this.boxes, this.drawing);
  final ui.Image page;
  final Rect place;
  final List<CoverBox> boxes;
  final CoverBox? drawing;

  Rect _rect(CoverBox b) => Rect.fromLTRB(place.left + b.left * place.width / 1000, place.top + b.top * place.height / 1000,
      place.left + b.right * place.width / 1000, place.top + b.bottom * place.height / 1000);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(page, Offset.zero & Size(page.width.toDouble(), page.height.toDouble()), place, Paint()..filterQuality = FilterQuality.medium);
    // Exactly as it is sent: solid black, square corners.
    for (final b in boxes) {
      canvas.drawRect(_rect(b), Paint()..color = Colors.black);
    }
    if (drawing case final d?) {
      canvas
        ..drawRect(_rect(d), Paint()..color = const Color(0xB3000000))
        ..drawRect(
            _rect(d),
            Paint()
              ..color = const Color(0xFF9DB7FF)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(_PagePainter old) => old.page != page || old.place != place || old.boxes != boxes || old.drawing != drawing;
}
