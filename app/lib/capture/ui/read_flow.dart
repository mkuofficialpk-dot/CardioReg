// Read, with the one-time blur check (decision of 17 Dec 2026: the doctor decides; values from a blurry page come
// back marked to check), and the look at what is covered. Used by the section screen, the Pages rows and Read all.

import 'package:flutter/material.dart';

import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/quality.dart';
import '../session/capture_controller.dart';
import 'add_flow.dart';
import 'cover_screen.dart';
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
  if (!context.mounted || !await coversChecked(context, c, sections)) return;
  for (final s in sections) {
    await c.read(s);
  }
}

/// Nothing leaves the tablet before someone has seen what is covered (or, if they chose so in Privacy, before the
/// tablet has found the name itself). False when the user turned back.
Future<bool> coversChecked(BuildContext context, CaptureController c, List<CaptureSection> sections, {bool again = false}) async {
  // Without an AI nothing is sent, and the section says what to do.
  final pages = c.pagesToCover(sections, again: again);
  if (pages.isEmpty || !await c.readerSetUp) return true;
  if (!context.mounted) return false;
  c.findCovers(pages);
  final done = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
    fullscreenDialog: true,
    builder: (_) => CoverScreen(controller: c, pageIds: [for (final p in pages) p.id]),
  ));
  return done ?? false;
}
