// Adding pages to a section from the camera, photos or files, with the scanner fallback and retakes.

import 'package:flutter/material.dart';

import '../model/capture_section.dart';
import '../session/capture_controller.dart';
import '../sources/sources.dart';
import 'sheets.dart';

class AddFlow {
  AddFlow(this.context, this.controller, this.section);
  final BuildContext context;
  final CaptureController controller;
  final CaptureSection section;

  void _say(String msg) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> camera() async {
    if (section == CaptureSection.icu && !controller.settings.icuTipsSeen) {
      final go = await icuTips(context, (_) => controller.markIcuTipsSeen());
      if (!go || !context.mounted) return;
    }
    final pages = await _scanOrPhoneCamera(pageLimit: 20);
    if (pages.isEmpty) return;
    await controller.addPages(section, Stream.fromIterable(pages));
  }

  Future<void> photos() async {
    try {
      final pages = await const PhotosSource().pick();
      if (pages.isEmpty) return;
      await controller.addPages(section, Stream.fromIterable(pages));
    } catch (e) {
      _say('Photos could not be opened. Allow access to photos for CardioReg in Android settings.');
    }
  }

  Future<void> files() async {
    const src = FilesSource();
    List<ChosenFile> files;
    try {
      files = await src.pick();
    } catch (e) {
      _say('Files could not be opened.');
      return;
    }
    for (final f in files) {
      try {
        final total = f.isPdf ? await src.pageCount(f) : 1;
        await controller.addPages(section, src.pages(f), label: f.name, total: total);
      } catch (e) {
        _say('${f.name} could not be opened. If it has a password, remove it and add it again.');
      }
    }
  }

  /// Retake one page: same place, new photo.
  Future<void> retake(String pageId) async {
    final pages = await _scanOrPhoneCamera(pageLimit: 1);
    if (pages.isEmpty) return;
    await controller.replacePage(pageId, pages.first);
  }

  Future<List<IncomingPage>> _scanOrPhoneCamera({required int pageLimit}) async {
    while (true) {
      try {
        return await const ScannerSource().scan(pageLimit: pageLimit);
      } on ScannerNotReady catch (e) {
        if (!context.mounted) return const [];
        final choice = await scannerNotReady(context, e.details);
        if (choice == ScannerChoice.retry) continue;
        if (choice == ScannerChoice.camera) return _phoneCamera(single: pageLimit == 1);
        return const [];
      }
    }
  }

  Future<List<IncomingPage>> _phoneCamera({required bool single}) async {
    final out = <IncomingPage>[];
    try {
      while (true) {
        final p = await const CameraSource().takeOne();
        if (p == null) break;
        out.add(p);
        if (single || !context.mounted) break;
        final more = await anotherPhoto(context, out.length);
        if (more != true) break;
      }
    } catch (e) {
      _say('The camera could not open. Allow camera access for CardioReg in Android settings.');
    }
    return out;
  }
}
