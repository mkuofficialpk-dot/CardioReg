// Read, with the one-time blur check (decision of 17 Dec 2026: the doctor decides; values from a blurry page come
// back marked to check). Used by the section screen, the Pages rows and Read all.

import 'package:flutter/material.dart';

import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/quality.dart';
import '../session/capture_controller.dart';
import 'add_flow.dart';
import 'sheets.dart';

Future<void> readWithCheck(BuildContext context, CaptureController c, List<CaptureSection> sections) async {
  final blurry = <CapturePage>[
    for (final s in sections)
      for (final p in (c.newPagesIn(s).isNotEmpty ? c.newPagesIn(s) : c.pagesIn(s)))
        if (p.quality.issues.contains(QualityIssue.blurry)) p,
  ];
  if (blurry.isNotEmpty) {
    final oneSection = sections.length == 1;
    final choice = await blurryBeforeRead(context, [
      for (final p in blurry) oneSection ? '${p.position + 1}' : '${p.section.title}, page ${p.position + 1}',
    ]);
    if (choice == null || !context.mounted) return;
    if (choice == BlurChoice.retake) {
      for (final p in blurry) {
        await AddFlow(context, c, p.section).retake(p.id);
        if (!context.mounted) return;
      }
      return;
    }
  }
  for (final s in sections) {
    await c.read(s);
  }
}
