import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/services.dart';
import 'app/session.dart';
import 'app/start_up.dart';
import 'domain/domain.dart';
import 'features/unlock/unlock_screen.dart';
import 'screens/backup.dart';
import 'screens/explore.dart';
import 'screens/home.dart';
import 'screens/settings.dart';
import 'screens/share_inbox.dart';
import 'screens/start_problem.dart';
import 'screens/syntax.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/floating_dock.dart';
import 'widgets/launch.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(
      [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight, DeviceOrientation.portraitUp]);
  final started = await startUp();
  Session.i.start();
  ShareInbox.init();
  runApp(CardioRegApp(started: started));
}

class CardioRegApp extends StatefulWidget {
  const CardioRegApp({super.key, required this.started});
  final Started started;
  @override
  State<CardioRegApp> createState() => _CardioRegAppState();
}

class _CardioRegAppState extends State<CardioRegApp> {
  late Started started = widget.started;

  @override
  Widget build(BuildContext context) {
    final services = started.services;
    final app = MaterialApp(
      title: 'CardioReg',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      navigatorKey: navKey,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: defaultSystemBars,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => Session.i.touch(),
          child: child,
        ),
      ),
      home: services == null
          ? StartProblemScreen(problem: started.problem!, onStarted: (s) => setState(() => started = s))
          : LaunchGate(
              child: ListenableBuilder(
                listenable: Session.i,
                builder: (context, _) => Session.i.person == null
                    ? UnlockScreen(restore: (context) => Backup.restore(context, null))
                    : Shell(person: Session.i.person!),
              ),
            ),
    );
    return services == null ? app : AppScope(services: services, child: app);
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key, required this.person});
  final Person person;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with UsesServices {
  int index = 0;

  /// Phone: the bottom bar is shrunk to the current tab (while scrolling down).
  bool mini = false;

  /// Records this person can see that need checking (badge on Patients, phone).
  int checks = 0;
  Timer? _recount;

  static const _filledIcons = [Icons.people_alt, Icons.manage_search, Icons.calculate, Icons.settings];

  @override
  void initState() {
    super.initState();
    // Something may have been shared to CardioReg while it was locked.
    WidgetsBinding.instance.addPostFrameCallback((_) => ShareInbox.check());
    app.patients.changes.addListener(_scheduleCount);
    DockPrefs.keepOpen.addListener(_keepOpenChanged);
    _count();
  }

  @override
  void dispose() {
    _recount?.cancel();
    app.patients.changes.removeListener(_scheduleCount);
    DockPrefs.keepOpen.removeListener(_keepOpenChanged);
    super.dispose();
  }

  // Records save as you type, so count once things settle.
  void _scheduleCount() {
    _recount?.cancel();
    _recount = Timer(const Duration(milliseconds: 600), _count);
  }

  Future<void> _count() async {
    try {
      final n = (await app.patients.all(widget.person)).where((r) => r.status == CaseStatus.check).length;
      if (mounted && n != checks) setState(() => checks = n);
    } catch (_) {
      // The badge is a hint; a failed count leaves the last one.
    }
  }

  void _keepOpenChanged() {
    if (DockPrefs.keepOpen.value && mini) setState(() => mini = false);
  }

  void _select(int i) => setState(() {
        index = i;
        mini = false;
      });

  bool _onScroll(ScrollUpdateNotification n) {
    if (DockPrefs.keepOpen.value) return false;
    final next = FloatingDock.miniAfter(n.metrics, n.scrollDelta ?? 0);
    if (next != null && next != mini) setState(() => mini = next);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final page = switch (index) {
      0 => HomeScreen(person: widget.person),
      1 => ExploreScreen(person: widget.person),
      2 => SyntaxScreen(person: widget.person),
      _ => SettingsScreen(person: widget.person),
    };
    if (isPhone(context)) {
      // The bar floats above the content; lists add its height to their end (MediaQuery bottom padding).
      return Scaffold(
        extendBody: true,
        body: NotificationListener<ScrollUpdateNotification>(
          onNotification: _onScroll,
          child: SafeArea(bottom: false, child: page),
        ),
        bottomNavigationBar: FloatingDock(
          items: NavRail.items,
          selectedIcons: _filledIcons,
          index: index,
          onSelect: _select,
          mini: mini,
          onExpand: () => setState(() => mini = false),
          badge: checks,
        ),
      );
    }
    return Scaffold(
      body: Row(children: [
        NavRail(index: index, onSelect: (i) => setState(() => index = i)),
        Expanded(child: SafeArea(left: false, child: page)),
      ]),
    );
  }
}
