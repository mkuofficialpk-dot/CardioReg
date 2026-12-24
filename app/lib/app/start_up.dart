import 'package:flutter/foundation.dart' show visibleForTesting;

import '../capture/capture_module.dart';
import '../data/auto_backup.dart';
import '../data/prefs.dart';
import '../data/secure_window.dart';
import '../data/store.dart';
import '../fields.dart';
import '../reader/ai_page_reader.dart';
import '../widgets/floating_dock.dart';
import 'services.dart';

/// How the app starts: with its [services], or with the [problem] that stops it.
class Started {
  const Started(AppServices this.services) : problem = null;
  const Started.failed(Object this.problem) : services = null;
  final AppServices? services;
  final Object? problem;
}

Future<Started> startUp() => startWith(open: _openRecords, extras: [_backup, _screenshots, _bottomBar, _reader]);

/// Only the records are needed to work. An extra that fails is skipped, and the app still opens.
@visibleForTesting
Future<Started> startWith({required Future<AppServices> Function() open, required List<Future<void> Function(AppServices)> extras}) async {
  final AppServices services;
  try {
    services = await open();
  } catch (e) {
    return Started.failed(e);
  }
  for (final extra in extras) {
    try {
      await extra(services);
    } catch (_) {
      // Each extra leaves itself in a safe state.
    }
  }
  return Started(services);
}

/// For records that can't be opened: keeps the old file under another name and starts empty, ready for a backup.
Future<Started> startEmpty() async {
  try {
    // First stop the automatic backup: an empty app must never write over the good backup file.
    await AutoBackup.i.disable();
    await Store.setAside();
  } catch (e) {
    return Started.failed(e);
  }
  return startUp();
}

Future<AppServices> _openRecords() async {
  if (Fields.sections.isEmpty) await Fields.load();
  return AppServices.local(await Store.open());
}

Future<void> _backup(AppServices services) async {
  Store.onChange = AutoBackup.i.markDirty;
  try {
    await AutoBackup.i.init(services.backups);
  } catch (_) {
    AutoBackup.i.startFailed();
    rethrow;
  }
}

Future<void> _screenshots(AppServices _) async {
  // If the choice can't be read, screenshots stay blocked.
  final allow = await Prefs.allowScreenshots().catchError((_) => false);
  await SecureWindow.apply(allowScreenshots: allow);
}

Future<void> _bottomBar(AppServices _) => DockPrefs.load();

/// Pages are read by the AIs added in Settings. Nothing is opened until the first page.
Future<void> _reader(AppServices _) async => CaptureModule.instance.reader = AiPageReader();
