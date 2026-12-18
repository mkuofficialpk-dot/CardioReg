// The Pages list: every section of the patient's file, how many pages each has, and Read all.
// Design v4 screens 3-7.

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../handoff.dart';
import '../model/section_read.dart';
import '../model/capture_section.dart';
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

  Widget _phone({bool inPane = false}) {
    final total = c.total;
    return Scaffold(
      backgroundColor: C.bg,
      appBar: _appBar(total, exit: inPane),
      body: c.loading ? const Center(child: CircularProgressIndicator()) : SafeArea(bottom: false, child: _list()),
      bottomNavigationBar: c.loading ? null : _bottom(total),
    );
  }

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
                onGenerateRoute: (_) => _PaneRoute<void>(const _ChooseSection()),
              ),
            ),
          ]),
        ),
      );

  PreferredSizeWidget _appBar(int total, {bool exit = false}) => AppBar(
        // On tablets the list's back arrow always leaves the module; system Back closes the open section first.
        leading: exit ? BackButton(onPressed: () => Navigator.of(context).pop()) : null,
        backgroundColor: C.bg,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: TitleWithSub('Pages', '${widget.patientLabel}, ${total == 0 ? 'no pages yet' : Copy.pages(total)}'),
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
              const PopupMenuItem(
                value: 'tips',
                height: 52,
                child: ListTile(
                    leading: Icon(Icons.help_outline), title: Text('How to photograph pages'), contentPadding: EdgeInsets.zero),
              ),
              const PopupMenuItem(
                value: 'privacy',
                height: 52,
                child: ListTile(leading: Icon(Icons.lock_outline), title: Text('Privacy'), contentPadding: EdgeInsets.zero),
              ),
              if (total > 0)
                const PopupMenuItem(
                  value: 'delete',
                  height: 52,
                  child: ListTile(
                    leading: Icon(Icons.delete_outline, color: C.red),
                    title: Text('Delete all pages', style: TextStyle(color: C.red)),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
            ],
          ),
        ],
      );

  Widget _list() {
    final counts = {for (final s in CaptureSection.values) s: c.pagesIn(s).length};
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
    final queued = CaptureSection.values.any((s) => c.stateOf(s) == ReadState.waiting || c.stateOf(s) == ReadState.reading);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
      if (offline) ...[
        const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.wifi_off, size: 18, color: C.ink3)),
          SizedBox(width: 8),
          Expanded(
            child: Text('No internet. Waiting sections continue by themselves when you\'re online.',
                style: TextStyle(fontSize: 14, color: C.ink2, height: 1.4)),
          ),
        ]),
        const SizedBox(height: 12),
      ],
      if (c.leftAt != null) ...[
        _LeftNote(at: c.leftAt!, pages: c.unreadCount, days: c.settings.deleteAfterDays),
        const SizedBox(height: 12),
      ],
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Text(Copy.pages(total), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: C.ink)),
        const SizedBox(width: 10),
        Expanded(child: Text(summary, style: const TextStyle(fontSize: 14, color: C.ink3))),
      ]),
      const SizedBox(height: 12),
      SectionBar(counts: counts),
      const SizedBox(height: 16),
      ClipRRect(
        borderRadius: BorderRadius.circular(CaptureTokens.rCard),
        child: Column(children: [
          for (final s in CaptureSection.values) ...[
            _SectionRow(
              controller: c,
              section: s,
              selected: _shown == s,
              onTap: () => _openSection(s),
              onRead: () => readWithCheck(context, c, [s]),
            ),
            if (s != CaptureSection.values.last) const Divider(height: 1, thickness: 1, color: C.divider),
          ],
        ]),
      ),
      if (queued || c.allRead) ...[
        const SizedBox(height: 12),
        Text(
          c.allRead
              ? 'Amber values can still be confirmed in the final check.'
              : 'One section is read at a time. ICU goes first when several are waiting.',
          style: const TextStyle(fontSize: 13, color: C.ink3, height: 1.4),
        ),
      ],
    ]);
  }

  Widget _bottom(int total) {
    if (total == 0) {
      return const BottomActions(children: [FilledButton(onPressed: null, child: Text('Add pages to read them'))]);
    }
    if (c.allRead) {
      final values = CaptureSection.values.fold<int>(0, (n, s) => n + c.valueCount(s));
      return BottomActions(children: [
        FilledButton(onPressed: _review, child: Text('Review all $values values')),
      ]);
    }
    final ready = c.unreadSections.where((s) => c.stateOf(s) != ReadState.waiting && c.stateOf(s) != ReadState.reading);
    if (c.canRead && ready.isNotEmpty) {
      final pages = ready.fold<int>(0, (n, s) => n + (c.newPagesIn(s).isEmpty ? c.pagesIn(s).length : c.newPagesIn(s).length));
      return BottomActions(children: [
        FilledButton(
            onPressed: () => readWithCheck(context, c, ready.toList()), child: Text('Read all ${Copy.pages(pages)}')),
        const SizedBox(height: 8),
        const Text(Copy.readHint, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.ink3)),
      ]);
    }
    return const BottomActions(children: [
      FilledButton(onPressed: null, child: Text('Review all values')),
      SizedBox(height: 8),
      Text('Available when every section is read', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: C.ink3)),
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

/// "You left 7 pages here yesterday at 6:40 pm. Unread pages are deleted after 7 days." (screen 5)
class _LeftNote extends StatelessWidget {
  const _LeftNote({required this.at, required this.pages, required this.days});
  final DateTime at;
  final int pages, days;

  static String when(DateTime at, DateTime now) {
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

  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.history, size: 18, color: C.ink3)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'You left ${Copy.pages(pages)} here ${when(at, DateTime.now())}. '
            'Unread pages are deleted after $days days.',
            style: const TextStyle(fontSize: 14, color: C.ink2, height: 1.4),
          ),
        ),
      ]);
}

class _SectionRow extends StatelessWidget {
  const _SectionRow(
      {required this.controller, required this.section, required this.onTap, required this.onRead, this.selected = false});
  final CaptureController controller;
  final CaptureSection section;

  /// Open in the pane beside the list (tablet).
  final bool selected;
  final VoidCallback onTap, onRead;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final pages = c.pagesIn(section);
    final state = c.stateOf(section);
    final read = c.readOf(section);
    final reading = state == ReadState.reading;
    final dark = section.readFirst || reading;
    final ink = dark ? Colors.white : (selected ? CaptureTokens.tonalInk : C.ink);
    final quiet = dark ? C.navInk : C.ink3;
    final warnInk = dark ? C.amber : CaptureTokens.warnAction;

    String sub;
    Color subInk = quiet;
    Widget? trailing;
    Widget? below;
    if (pages.isEmpty) {
      sub = 'No pages yet';
      trailing = Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.add, color: dark ? Colors.white : C.blue));
    } else if (reading) {
      final p = c.progressOf(section);
      sub = p == null ? 'Reading' : 'Reading, page ${(p.$1 + 1).clamp(1, p.$2)} of ${p.$2}';
      below = Padding(
        padding: const EdgeInsets.only(top: 8),
        child: LinearProgressIndicator(
          value: p == null || p.$2 == 0 ? null : p.$1 / p.$2,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
          backgroundColor: const Color(0x33FFFFFF),
          color: const Color(0xFF7FA6FF),
        ),
      );
    } else if (state == ReadState.waiting) {
      sub = 'Waiting, next in line';
      trailing = _small('Cancel', () => c.cancelRead(section));
    } else if (state == ReadState.failed && read?.failure == ReadFailure.offline) {
      sub = 'Waiting for internet';
      trailing = Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.wifi_off, color: dark ? Colors.white : C.blue));
    } else if (state == ReadState.failed) {
      sub = 'Couldn\'t read: ${read?.failureText ?? 'something went wrong'}';
      subInk = dark ? const Color(0xFFFF8A80) : C.red;
      if (read?.failure != ReadFailure.notSetUp) trailing = _small('Retry', () => c.read(section));
    } else if (state == ReadState.read) {
      final fresh = c.newPagesIn(section).length;
      final toCheck = c.toCheckCount(section);
      final values = c.valueCount(section);
      if (fresh > 0) {
        sub = '${fresh == 1 ? '1 new page' : '$fresh new pages'}, not read yet';
        trailing = _small('Read', onRead);
      } else if (toCheck > 0) {
        sub = '$values values, $toCheck to check';
        trailing = _ToCheck(dark: dark);
      } else {
        sub = '$values values, checked';
        trailing = const Padding(padding: EdgeInsets.all(12), child: Icon(Icons.check_circle_outline, color: C.green));
      }
    } else {
      final retake = pages.where(CaptureController.needsRetake).length;
      if (retake > 0) {
        sub = '${Copy.pages(pages.length)}, ${retake == 1 ? 'retake suggested' : '$retake to retake'}';
        subInk = warnInk;
      } else if (pages.any((p) => p.quality.isPending)) {
        sub = '${Copy.pages(pages.length)}, checking';
      } else {
        sub = '${Copy.pages(pages.length)}, not read yet';
      }
      trailing = c.canRead ? _small('Read', onRead) : null;
    }

    return Semantics(
      selected: selected,
      child: Material(
        color: dark ? (selected ? C.navActive : C.nav) : (selected ? CaptureTokens.tonal : C.surface),
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(children: [
                Container(
                  width: 4,
                  height: 40,
                  decoration: BoxDecoration(
                    color: dark ? (selected ? Colors.white : const Color(0xFF7FA6FF)) : SectionStyle.of(section).color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(section.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink)),
                    const SizedBox(height: 2),
                    Text(sub, style: TextStyle(fontSize: 13, color: subInk, fontWeight: subInk == quiet ? FontWeight.w400 : FontWeight.w600)),
                    if (below != null) below,
                  ]),
                ),
                if (trailing != null) trailing,
              ]),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _small(String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(left: 8),
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: CaptureTokens.tonal,
            foregroundColor: CaptureTokens.tonalInk,
            minimumSize: const Size(72, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          onPressed: onTap,
          child: Text(label),
        ),
      );
}

class _ToCheck extends StatelessWidget {
  const _ToCheck({required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: const BoxDecoration(color: C.amber, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text('To check',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: dark ? C.amber : CaptureTokens.warnAction)),
        ]),
      );
}

/// The pane's first screen on tablets, before a section is chosen.
class _ChooseSection extends StatelessWidget {
  const _ChooseSection();

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: C.bg,
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.touch_app_outlined, size: 40, color: C.ink4),
              SizedBox(height: 12),
              Text('Choose a section', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: C.ink)),
              SizedBox(height: 6),
              Text('Its pages, or its values once read, open here.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: C.ink3, height: 1.4)),
            ]),
          ),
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
