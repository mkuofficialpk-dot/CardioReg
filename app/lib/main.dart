import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/auto_backup.dart';
import 'data/secure_window.dart';
import 'data/store.dart';
import 'fields.dart';
import 'screens/explore.dart';
import 'screens/home.dart';
import 'screens/lock.dart';
import 'screens/settings.dart';
import 'screens/share_inbox.dart';
import 'screens/syntax.dart';
import 'theme.dart';
import 'widgets/common.dart';

final navKey = GlobalKey<NavigatorState>();

/// Who is using the app, and the auto-lock timer.
class Session extends ChangeNotifier with WidgetsBindingObserver {
  static final i = Session();
  static const idleLimit = Duration(minutes: 2);

  Person? person;
  DateTime _last = DateTime.now();
  DateTime? _pausedAt;
  Timer? _timer;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (person != null && DateTime.now().difference(_last) > idleLimit) lock();
    });
  }

  void touch() => _last = DateTime.now();

  void unlock(Person p) {
    person = p;
    touch();
    notifyListeners();
  }

  void lock() {
    if (person == null) return;
    navKey.currentState?.popUntil((r) => r.isFirst);
    person = null;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
      AutoBackup.i.run(); // leaving the app: save any unsaved changes to the backup now
    }
    if (s == AppLifecycleState.resumed && _pausedAt != null && DateTime.now().difference(_pausedAt!) > idleLimit) lock();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(
      [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight, DeviceOrientation.portraitUp]);
  Object? error;
  try {
    await Fields.load();
    await Store.open();
    await AutoBackup.i.init();
    await SecureWindow.apply(allowScreenshots: await Prefs.allowScreenshots());
  } catch (e) {
    error = e;
  }
  Session.i.start();
  ShareInbox.init();
  runApp(CardioRegApp(startupError: error));
}

class CardioRegApp extends StatelessWidget {
  const CardioRegApp({super.key, this.startupError});
  final Object? startupError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CardioReg',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      navigatorKey: navKey,
      builder: (context, child) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => Session.i.touch(),
        child: child,
      ),
      home: startupError != null
          ? _StartupError(startupError!)
          : ListenableBuilder(
              listenable: Session.i,
              builder: (context, _) => Session.i.person == null ? const LockScreen() : Shell(person: Session.i.person!),
            ),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key, required this.person});
  final Person person;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int index = 0;

  @override
  void initState() {
    super.initState();
    // Something may have been shared to CardioReg while it was locked.
    WidgetsBinding.instance.addPostFrameCallback((_) => ShareInbox.check());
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
      return Scaffold(
        body: SafeArea(child: page),
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (i) => setState(() => index = i),
          backgroundColor: C.surface,
          indicatorColor: C.blueSoft,
          destinations: [
            for (final it in NavRail.items) NavigationDestination(icon: Icon(it.$1), label: it.$2),
          ],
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

class _StartupError extends StatelessWidget {
  const _StartupError(this.error);
  final Object error;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SizedBox(
            width: 560,
            child: Panel(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('CardioReg could not open its data',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                const Text(
                    'Your records have not been changed. Close the app and open it again. If this keeps happening, send this message to the developer:',
                    style: TextStyle(fontSize: 15, height: 1.45, color: C.ink2)),
                const SizedBox(height: 12),
                SelectableText('$error', style: const TextStyle(fontSize: 13, color: C.ink3)),
              ]),
            ),
          ),
        ),
      );
}
