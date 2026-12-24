import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/services.dart';
import 'app/session.dart';
import 'app/start_up.dart';
import 'data/prefs.dart';
import 'domain/domain.dart';
import 'features/backup/backup_pages.dart';
import 'features/explore/explore_model.dart';
import 'features/explore/explore_screen.dart';
import 'features/patients/patients_model.dart';
import 'features/patients/patients_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/syntax/syntax_model.dart';
import 'features/syntax/syntax_screen.dart';
import 'features/unlock/start_problem_screen.dart';
import 'features/unlock/unlock_screen.dart';
import 'screens/share_inbox.dart';
import 'theme.dart';
import 'widgets/common.dart' show isPhone;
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
                    ? UnlockScreen(restore: (context) => openRestore(context, null))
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

  /// The patients and how many need checking (the number on the first tab).
  late final patients = PatientsModel(app.patients, widget.person, lastBackup: Prefs.lastBackup);

  /// The group found in Explore stays while switching tabs.
  late final explore = ExploreModel(app.patients, app.groups, app.audit, widget.person);
  late final syntax = SyntaxModel();

  @override
  void initState() {
    super.initState();
    // Something may have been shared to CardioReg while it was locked.
    WidgetsBinding.instance.addPostFrameCallback((_) => ShareInbox.check());
    DockPrefs.keepOpen.addListener(_keepOpenChanged);
    patients.load();
  }

  @override
  void dispose() {
    DockPrefs.keepOpen.removeListener(_keepOpenChanged);
    patients.dispose();
    explore.dispose();
    syntax.dispose();
    super.dispose();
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
      0 => PatientsScreen(person: widget.person, model: patients, compact: mini, onSettings: () => _select(3)),
      1 => ExploreScreen(person: widget.person, model: explore),
      2 => SyntaxScreen(model: syntax),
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
        bottomNavigationBar: ListenableBuilder(
          listenable: patients,
          builder: (context, _) => FloatingDock(
            index: index,
            onSelect: _select,
            mini: mini,
            onExpand: () => setState(() => mini = false),
            badge: patients.toCheck,
          ),
        ),
      );
    }
    return Scaffold(
      body: Row(children: [
        ListenableBuilder(
          listenable: patients,
          builder: (context, _) =>
              SideDock(index: index, onSelect: _select, badge: patients.toCheck, person: widget.person, onLock: Session.i.lock),
        ),
        Expanded(child: SafeArea(left: false, child: page)),
      ]),
    );
  }
}
