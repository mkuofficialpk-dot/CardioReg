// The Pages list: every section of the patient's file, how many pages each has, and Read all.
// Design v4 screens 3-7.

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../handoff.dart';
import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/section_read.dart';
import '../session/capture_controller.dart';
import 'copy.dart';
import 'kit/capture_theme.dart';
import 'kit/capture_tokens.dart';
import 'section_screen.dart';
import 'privacy_screen.dart';
import 'read_flow.dart';
import 'sheets.dart';
import 'widgets.dart';

class PagesScreen extends StatefulWidget {
  const PagesScreen({super.key, required this.controller, required this.patientLabel, this.onReview});
  final CaptureController controller;
  final String patientLabel;

  /// The app's Import review (null when the module was opened without a record to add values to).
  final CaptureReview? onReview;

  @override
  State<PagesScreen> createState() => _PagesScreenState();
}

class _PagesScreenState extends State<PagesScreen> {
  CaptureController get c => widget.controller;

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
    if (m == null || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
    c.message = null;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m)));
  }

  // ------------------------------------------------------------------ tablet: list beside the section

  /// Width of the section list on tablets (design v4 tablet).
  static const _listWidth = 360.0;

  /// The section pane on the right, with its own back stack (tablet only).
  final _pane = GlobalKey<NavigatorState>();
  late final _observer = _PaneObserver(_paneChanged);
  late final _observers = <NavigatorObserver>[_observer];

  /// Screens open in the pane above "Choose a section", and the section they belong to.
  int _depth = 0;
  CaptureSection? _shown;

  bool _wide(BuildContext context) => MediaQuery.sizeOf(context).width >= CaptureTokens.phoneMaxWidth;

  void _openSection(CaptureSection s) {
    final pane = _pane.currentState;
    if (!_wide(context) || pane == null) {
      openSection(context, c, s);
      return;
    }
    setState(() => _shown = s);
    pane.pushAndRemoveUntil(_PaneRoute<void>(sectionScreenFor(c, s)), (r) => r.isFirst);
  }

  // Called while the pane's navigator is busy, so the change is applied right after.
  void _paneChanged() {
    Future.microtask(() {
      if (!mounted) return;
      final depth = _observer.depth;
      if (depth != _depth || (depth == 0 && _shown != null)) {
        setState(() {
          _depth = depth;
          if (depth == 0) _shown = null;
        });
      }
    });
  }

  Future<void> _deleteAll() async {
    if (await confirmDeleteAll(context, c.total)) await c.deleteAll();
  }

  @override
  Widget build(BuildContext context) => CaptureTheme(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) => _wide(context) ? _tablet() : _phone(),
        ),
      );

  /// The list of sections. On tablets ([inPane]) the main action stands on the right, where there is room for it.
  Widget _phone({bool inPane = false}) => Scaffold(
        backgroundColor: C.bg,
        appBar: _appBar(exit: inPane),
        body: c.loading ? const Center(child: CircularProgressIndicator()) : SafeArea(bottom: inPane, child: _list(tablet: inPane)),
        bottomNavigationBar: c.loading || inPane ? null : _bottom(),
      );

  /// Design v4 tablet: the section list stays on the left, the chosen section opens on the right.
  /// Back closes the section first, then leaves the module.
  Widget _tablet() => PopScope(
        canPop: _depth == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _pane.currentState?.maybePop();
        },
        child: Scaffold(
          backgroundColor: C.bg,
          body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: _listWidth, child: _phone(inPane: true)),
            const VerticalDivider(width: 1, thickness: 1, color: C.border),
            Expanded(
              child: Navigator(
                key: _pane,
                observers: _observers,
                onGenerateRoute: (_) => _PaneRoute<void>(CaptureTheme(
                  child: ListenableBuilder(
                    listenable: c,
                    builder: (context, _) => Scaffold(
                      backgroundColor: C.bg,
                      body: const _ChooseSection(),
                      bottomNavigationBar: c.loading ? null : _bottom(),
                    ),
                  ),
                )),
              ),
            ),
          ]),
        ),
      );

  static bool _busy(ReadState s) => s == ReadState.waiting || s == ReadState.reading;

  /// Reading has begun: from here the rows say how each section stands, and the page count steps back.
  bool get _started => CaptureSection.values.any((s) => c.stateOf(s) != ReadState.notRead);

  PreferredSizeWidget _appBar({bool exit = false}) {
    final total = c.total;
    final reading = CaptureSection.values.where((s) => _busy(c.stateOf(s))).length;
    final stand = total == 0
        ? 'no pages yet'
        : reading > 0
            ? 'reading ${reading == 1 ? '1 section' : '$reading sections'}'
            : c.allRead
                ? 'all read'
                : Copy.pages(total);
    return CaptureBar(
      // On tablets the list's back arrow always leaves the module; system Back closes the open section first.
      leading: exit ? BackButton(onPressed: () => Navigator.of(context).pop()) : null,
      title: 'Pages',
      sub: '${widget.patientLabel}, $stand',
      actions: [
        PopupMenuButton<String>(
          tooltip: 'More',
          icon: const Icon(Icons.more_vert),
          onSelected: (v) {
            if (v == 'tips') photoTips(context);
            if (v == 'privacy') {
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PrivacyScreen(controller: c)));
            }
            if (v == 'delete') _deleteAll();
          },
          itemBuilder: (_) => [
            menuItem('tips', Icons.help_outline, 'How to photograph pages'),
            menuItem('privacy', Icons.lock_outline, 'Privacy'),
            if (total > 0) menuItem('delete', Icons.delete_outline, 'Delete all pages', danger: true),
          ],
        ),
      ],
    );
  }

  Widget _list({required bool tablet}) {
    final total = c.total;
    final read = c.pages.where(c.isRead).length;
    final retake = c.retakeCount;
    final summary = total == 0
        ? 'Start with any section'
        : [
            if (retake > 0) '$retake to retake',
            read == 0 ? 'none read yet' : '$read read',
          ].join(', ');
    final offline = CaptureSection.values
        .any((s) => c.stateOf(s) == ReadState.failed && c.readOf(s)?.failure == ReadFailure.offline);
    final queued = CaptureSection.values.any((s) => _busy(c.stateOf(s)));
    return ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, tablet ? 16 : listEnd), children: [
      if (offline) const QuietNote(Icons.wifi_off, 'No internet. Waiting sections continue by themselves when you\'re online.'),
      if (c.leftAt != null)
        QuietNote(
            Icons.history,
            'You left ${Copy.pages(c.unreadCount)} here ${leftWhen(c.leftAt!, DateTime.now())}. '
            'Unread pages are deleted after ${c.settings.deleteAfterDays} days.'),
      if (!_started) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(Copy.pages(total), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: C.ink, letterSpacing: -.6)),
            const SizedBox(width: 12),
            Expanded(child: Text(summary, style: const TextStyle(fontSize: 14, color: C.ink3))),
          ]),
        ),
        const SizedBox(height: 10),
        if (!tablet) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: SectionBar(counts: {for (final s in CaptureSection.values) s: c.pagesIn(s).length}),
          ),
          const SizedBox(height: 18),
        ],
      ],
      KitGroup(children: [
        for (final s in CaptureSection.values)
          if (s != CaptureSection.notSure || !_started || c.pagesIn(s).isNotEmpty)
            _SectionRow(
              controller: c,
              section: s,
              started: _started,
              tablet: tablet,
              selected: _shown == s,
              onTap: () => _openSection(s),
              onRead: () => readWithCheck(context, c, [s]),
            ),
      ]),
      if (queued || c.allRead)
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 12, 2, 0),
          child: Text(
            c.allRead ? 'Amber values can still be confirmed in the final check.' : Copy.queueNote,
            style: const TextStyle(fontSize: 13, color: C.ink4, height: 1.45),
          ),
        ),
    ]);
  }

  Widget _bottom() {
    if (c.total == 0) {
      return const BottomActions(children: [FilledButton(onPressed: null, child: Text('Add pages to read them'))]);
    }
    if (c.allRead) {
      final values = CaptureSection.values.fold<int>(0, (n, s) => n + c.valueCount(s));
      return BottomActions(children: [
        FilledButton(onPressed: _review, child: Text('Review all $values values')),
      ]);
    }
    final ready = c.unreadSections.where((s) => !_busy(c.stateOf(s)));
    if (c.canRead && ready.isNotEmpty) {
      final pages = ready.fold<int>(0, (n, s) => n + (c.newPagesIn(s).isEmpty ? c.pagesIn(s).length : c.newPagesIn(s).length));
      return BottomActions(hint: Copy.readHint, children: [
        FilledButton(
            onPressed: () => readWithCheck(context, c, ready.toList()), child: Text('Read all ${Copy.pages(pages)}')),
      ]);
    }
    return const BottomActions(hint: 'Available when every section is read', children: [
      FilledButton(onPressed: null, child: Text('Review all values')),
    ]);
  }

  /// Screen 40: every section's values together in the app's Import review. When they are added, the photos are
  /// deleted and the module closes, reporting how many (screen 41).
  Future<void> _review() async {
    final review = widget.onReview;
    if (review == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Open the patient\'s record to add these values.')));
      return;
    }
    final added = await review(c.handoff());
    if (!added || !mounted) return;
    final deleted = await c.finishAfterReview();
    if (mounted) Navigator.of(context).pop(deleted);
  }
}

/// "yesterday at 6:40 pm" (screen 5).
String leftWhen(DateTime at, DateTime now) {
  final local = at.toLocal(), today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final time = '$h:${local.minute.toString().padLeft(2, '0')} ${local.hour < 12 ? 'am' : 'pm'}';
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'today at $time';
  if (diff == 1) return 'yesterday at $time';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return 'on ${local.day} ${months[local.month - 1]} at $time';
}

/// One section: how it stands in words, and at the right the one thing to do with it.
class _SectionRow extends StatelessWidget {
  const _SectionRow({
    required this.controller,
    required this.section,
    required this.started,
    required this.tablet,
    required this.onTap,
    required this.onRead,
    this.selected = false,
  });
  final CaptureController controller;
  final CaptureSection section;

  /// Reading has begun somewhere, so unread sections offer Read instead of showing their pages.
  final bool started;

  /// Beside the open section: no navy row, the open one is soft blue.
  final bool tablet;
  final bool selected;
  final VoidCallback onTap, onRead;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final pages = c.pagesIn(section);
    final state = c.stateOf(section);
    final read = c.readOf(section);
    // The section read first stands out on the phone (design v4: the ICU sheet is the front page of the file).
    final navy = section.readFirst && !tablet;
    final ink = navy ? Colors.white : (selected ? C.tonalInk : C.ink);
    final quiet = navy ? CaptureTokens.darkInk : C.ink4;
    final warn = navy ? const Color(0xFFFDB022) : CaptureTokens.toCheck;
    final action = navy ? CaptureTokens.darkBar : C.blue;

    String sub;
    Color? strong;
    Widget? trailing;
    Widget? below;
    Widget icon(IconData i, [Color? color]) =>
        Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Icon(i, size: 24, color: color ?? action));
    Widget small(String label, VoidCallback onTap) => SoftButton(small: true, label: label, onPressed: onTap);

    if (pages.isEmpty) {
      sub = c.allRead ? 'No pages added' : 'No pages yet';
      trailing = c.allRead ? null : icon(Icons.add);
    } else {
      switch (state) {
        case ReadState.reading:
          final p = c.progressOf(section);
          sub = p == null ? 'Reading' : Copy.readingProgress(p.$1, p.$2);
          below = Padding(
            padding: const EdgeInsets.only(top: 8, right: 4),
            child: LinearProgressIndicator(
              value: p == null || p.$2 == 0 ? null : p.$1 / p.$2,
              minHeight: 7,
              borderRadius: BorderRadius.circular(4),
              backgroundColor: navy ? const Color(0x33FFFFFF) : C.track,
              color: action,
            ),
          );
        case ReadState.waiting:
          sub = 'Waiting to be read';
          trailing = small('Cancel', () => c.cancelRead(section));
        case ReadState.failed when read?.failure == ReadFailure.offline:
          sub = 'Waiting for internet';
          trailing = icon(Icons.wifi_off);
        case ReadState.failed:
          sub = 'Couldn\'t read: ${read?.failureText ?? 'something went wrong'}';
          strong = navy ? const Color(0xFFFDA29B) : C.red;
          if (read?.failure != ReadFailure.notSetUp) {
            trailing = small(read?.failure == ReadFailure.cover ? 'Check' : 'Retry', onRead);
          }
        case ReadState.read:
          final fresh = c.newPagesIn(section).length;
          final toCheck = c.toCheckCount(section);
          final values = c.valueCount(section);
          if (fresh > 0) {
            sub = '${fresh == 1 ? '1 new page' : '$fresh new pages'}, not read yet';
            trailing = small('Read', onRead);
          } else if (toCheck > 0) {
            sub = '$values values, $toCheck to check';
            trailing = Padding(padding: const EdgeInsets.only(right: 4), child: DotWord('To check', warn));
          } else {
            sub = '$values values, checked';
            trailing = icon(Icons.check_circle_outline, navy ? const Color(0xFF47CD89) : C.green);
          }
        case ReadState.notRead:
          final retake = pages.where(CaptureController.needsRetake).length;
          if (retake > 0) {
            sub = '${Copy.pages(pages.length)}, ${retake == 1 ? 'retake suggested' : '$retake to retake'}';
            strong = warn;
          } else if (pages.any((p) => p.quality.isPending)) {
            sub = '${Copy.pages(pages.length)}, checking';
          } else {
            sub = '${Copy.pages(pages.length)}${started ? ', not read yet' : section.readFirst ? ', read first, most carefully' : ''}';
          }
          trailing = started && c.canRead
              ? small('Read', onRead)
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  _Stack(controller: c, pages: pages),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right, size: 22, color: navy ? CaptureTokens.darkInk : C.ink4),
                ]);
      }
    }

    return Semantics(
      selected: selected,
      child: Material(
        color: navy ? C.nav : (selected ? C.tonal : C.surface),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 70),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
              child: Row(children: [
                SectionTab(navy ? CaptureTokens.darkBar : sectionColor(section)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(section.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: ink)),
                    const SizedBox(height: 2),
                    Text(sub,
                        style: TextStyle(
                            fontSize: 13.5, height: 1.35, color: strong ?? quiet, fontWeight: strong == null ? FontWeight.w400 : FontWeight.w600)),
                    if (below != null) below,
                  ]),
                ),
                if (trailing != null) ...[const SizedBox(width: 10), trailing],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The first pages of a section, lying on each other.
class _Stack extends StatelessWidget {
  const _Stack({required this.controller, required this.pages});
  final CaptureController controller;
  final List<CapturePage> pages;

  static const _w = 26.0, _h = 35.0, _step = 15.0;

  @override
  Widget build(BuildContext context) {
    final shown = pages.take(3).toList();
    return ExcludeSemantics(
      child: SizedBox(
        width: _w + _step * (shown.length - 1),
        height: _h,
        child: Stack(children: [
          for (final (i, p) in shown.indexed)
            Positioned(
              left: i * _step,
              width: _w,
              height: _h,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: const [BoxShadow(color: Color(0x33101828), blurRadius: 3, offset: Offset(0, 1))],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: PageThumb(controller: controller, pageId: p.id, width: 90),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The pane's first screen on tablets, before a section is chosen.
class _ChooseSection extends StatelessWidget {
  const _ChooseSection();

  @override
  Widget build(BuildContext context) => const Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.touch_app_outlined, size: 40, color: C.ink4),
            SizedBox(height: 12),
            Text('Choose a section', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: C.ink)),
            SizedBox(height: 6),
            Text('Its pages, or its values once read, open here.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: C.ink3, height: 1.4)),
          ]),
        ),
      );
}

/// A quick fade when switching sections in the pane.
class _PaneRoute<T> extends PageRouteBuilder<T> {
  _PaneRoute(Widget page)
      : super(
          transitionDuration: const Duration(milliseconds: 180),
          reverseTransitionDuration: const Duration(milliseconds: 150),
          pageBuilder: (_, __, ___) => page,
          transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
        );
}

/// Counts the screens in the pane, so Back and the highlighted section stay right.
class _PaneObserver extends NavigatorObserver {
  _PaneObserver(this.onChange);
  final VoidCallback onChange;
  int _routes = 0;

  /// Screens above "Choose a section".
  int get depth => _routes > 0 ? _routes - 1 : 0;

  void _set(int n) {
    _routes = n;
    onChange();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(_routes + 1);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(_routes - 1);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _set(_routes - 1);
}
