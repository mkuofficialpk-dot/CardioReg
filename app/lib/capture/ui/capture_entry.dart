// How the rest of CardioReg opens the module. This is the only UI the app imports.

import 'package:flutter/material.dart';

import '../capture_module.dart';
import '../session/capture_controller.dart';
import 'pages_screen.dart';

class CaptureEntry {
  const CaptureEntry._();

  /// Opens the Pages list for a record. If the module cannot open, says why; the app is not affected.
  static Future<void> open(BuildContext context, {required String caseId, required String patientLabel}) async {
    final module = CaptureModule.instance;
    if (!await module.open()) {
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Adding pages is not available'),
          content: Text(module.unavailableReason ?? 'Please try again later.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
      return;
    }
    if (!context.mounted) return;
    final controller = CaptureController(
        caseId: caseId, repository: module.repository, vault: module.vault, queue: module.queue);
    controller.load();
    try {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => PagesScreen(controller: controller, patientLabel: patientLabel),
      ));
    } finally {
      controller.dispose();
    }
  }
}
