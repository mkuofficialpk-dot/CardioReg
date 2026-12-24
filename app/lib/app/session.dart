import 'dart:async';

import 'package:flutter/material.dart';

import '../data/auto_backup.dart';
import '../domain/domain.dart';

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
