// How the rest of CardioReg opens the module. This is the only UI the app imports.

import 'package:flutter/material.dart';

import '../capture_module.dart';
import '../handoff.dart';
import '../model/case_facts.dart';
import '../session/capture_controller.dart';
import 'pages_screen.dart';

class CaptureEntry {
  const CaptureEntry._();

  /// Opens the Pages list for a record. If the module cannot open, says why; the app is not affected.
  /// [facts]: the names and numbers to cover on every page, and the dates that place a result before or after surgery.
  /// [onReview] shows the app's Import review for the values (design v4 screen 40) and says whether they were added.
  static Future<void> open(
    BuildContext context, {
    required String caseId,
    required String patientLabel,
    CaseFacts facts = CaseFacts.none,
    CaptureReview? onReview,
  }) async {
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
        caseId: caseId, facts: facts, repository: module.repository, vault: module.vault, queue: module.queue, finder: module.finder);
    controller.load();
    int? deleted;
    try {
      deleted = await Navigator.of(context).push<int>(MaterialPageRoute<int>(
        builder: (_) => PagesScreen(controller: controller, patientLabel: patientLabel, onReview: onReview),
      ));
    } finally {
      controller.dispose();
    }
    // Screen 41: values added, photos gone.
    if (deleted != null && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Row(children: [
            const Icon(Icons.lock_outline, color: Colors.white, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(deleted == 0
                  ? 'Values added. The photos are kept, encrypted, as set in Privacy.'
                  : 'Values added. The ${deleted == 1 ? 'photo was' : '$deleted photos were'} deleted from this tablet.'),
            ),
          ]),
        ));
    }
  }
}
