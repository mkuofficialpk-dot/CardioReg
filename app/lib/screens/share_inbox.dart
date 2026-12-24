import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../domain/domain.dart';
import '../app/session.dart';
import '../features/import_review/import_screen.dart';
import '../features/record/record_screen.dart';

/// Text shared to CardioReg (Share → CardioReg from Claude) opens the import review once someone is unlocked.
class ShareInbox {
  static const _ch = MethodChannel('cardioreg/share');

  static void init() {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'shared') await check();
    });
  }

  static Future<void> check() async {
    final p = Session.i.person;
    if (p == null) return; // stays waiting until unlock
    String? text;
    try {
      text = await _ch.invokeMethod<String>('take');
    } catch (_) {
      return;
    }
    if (text == null || text.trim().isEmpty) return;
    final nav = navKey.currentState;
    if (nav == null) return;
    final rec = await nav.push<CaseRecord>(MaterialPageRoute(builder: (_) => ImportScreen(person: p, initialText: text)));
    if (rec != null) await nav.push(MaterialPageRoute(builder: (_) => RecordScreen(record: rec, person: p)));
  }
}
