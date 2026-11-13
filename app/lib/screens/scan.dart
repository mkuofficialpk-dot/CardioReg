import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../data/scan_parser.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'import.dart';

/// Scan printed pages with Google's on-device scanner, read the text on the tablet (no internet),
/// then review the values. Photos are deleted when the review closes. Returns the record written, or null.
Future<CaseRecord?> scanForm(BuildContext context, Person person, {CaseRecord? target}) async {
  var images = await _googleScanner(context);
  if (images == null) {
    // Google's scanner is not available on this device: offer the camera or the gallery instead.
    if (!context.mounted) return null;
    images = await _fallback(context);
  }
  if (images == null || images.isEmpty || !context.mounted) return null;
  final pagesTaken = images;
  void cleanUp() {
    for (final p in pagesTaken) {
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
  }

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(children: [
          SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
          SizedBox(width: 18),
          Expanded(child: Text('Reading the pages on this tablet…', style: TextStyle(fontSize: 16))),
        ]),
      ),
    ),
  );
  final pages = <List<String>>[];
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    for (final p in pagesTaken) {
      final t = await recognizer.processImage(InputImage.fromFilePath(p));
      pages.add([for (final b in t.blocks) for (final l in b.lines) l.text]);
    }
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      toast(context, 'Could not read the pages: $e');
    }
    cleanUp();
    return null;
  } finally {
    recognizer.close();
  }
  if (!context.mounted) {
    cleanUp();
    return null;
  }
  Navigator.of(context, rootNavigator: true).pop();

  final (result, sources) = ScanParser.parse(pages);
  if (result.values.isEmpty) {
    cleanUp();
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('No known values found', style: TextStyle(fontWeight: FontWeight.w700)),
        content: SizedBox(
          width: 460,
          child: Text(
            [
              'CardioReg did not recognise this form’s layout yet. Nothing was saved and the photos were deleted.',
              if (result.problems.isNotEmpty) '\n${result.problems.join('\n')}',
              '\nFor this file, use Import from Claude, or type the values. '
                  'Send a sample of this form (names covered) so it can be added.',
            ].join('\n'),
            style: const TextStyle(fontSize: 15, height: 1.45, color: C.ink2),
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
    return null;
  }
  if (!context.mounted) {
    cleanUp();
    return null;
  }
  return Navigator.of(context).push<CaseRecord>(MaterialPageRoute(
    builder: (_) => ImportScreen(
      person: person,
      target: target,
      preparsed: result,
      sources: sources,
      scanImages: pagesTaken,
      sourceLabel: 'the scan',
    ),
  ));
}

/// Google's document scanner. Returns the page images, [] if the user cancelled, or null if it cannot run here.
Future<List<String>?> _googleScanner(BuildContext context) async {
  final scanner = DocumentScanner(
    options: DocumentScannerOptions(
      mode: ScannerMode.full,
      pageLimit: 10,
      documentFormats: {DocumentFormat.jpeg},
      isGalleryImport: true,
    ),
  );
  try {
    final res = await scanner.scanDocument();
    return List<String>.from(res.images ?? const <String>[]);
  } catch (e) {
    final msg = '$e'.toLowerCase();
    if (msg.contains('cancel')) return [];
    _lastError = '$e';
    return null;
  } finally {
    scanner.close();
  }
}

String? _lastError;

/// Shown only when Google's scanner cannot start. Plain words first; technical details folded away.
Future<List<String>?> _fallback(BuildContext context) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Scanner not available', style: TextStyle(fontWeight: FontWeight.w700)),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text(
              'Google’s document scanner could not start on this device. This usually means Google Play services '
              'needs an update, or is still downloading the scanner the first time.\n\n'
              'You can still take photos of the pages with the camera, or choose photos you already took.',
              style: TextStyle(fontSize: 15, height: 1.45, color: C.ink2),
            ),
            if (_lastError != null)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Technical details', style: TextStyle(fontSize: 14, color: C.ink3)),
                children: [
                  SelectableText(_lastError!.split('\n').take(6).join('\n'),
                      style: const TextStyle(fontSize: 12, color: C.ink3, fontFamily: 'monospace')),
                ],
              ),
          ]),
        ),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        OutlinedButton(onPressed: () => Navigator.pop(c, 'gallery'), child: const Text('Choose photos')),
        FilledButton(onPressed: () => Navigator.pop(c, 'camera'), child: const Text('Use camera')),
      ],
    ),
  );
  if (choice == null || !context.mounted) return null;
  final picker = ImagePicker();
  try {
    if (choice == 'gallery') {
      final files = await picker.pickMultiImage(imageQuality: 90, limit: 10);
      return files.map((f) => f.path).toList();
    }
    final pages = <String>[];
    while (pages.length < 10) {
      final f = await picker.pickImage(source: ImageSource.camera, imageQuality: 90);
      if (f == null) break;
      pages.add(f.path);
      if (!context.mounted) break;
      final more = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Page ${pages.length} added', style: const TextStyle(fontWeight: FontWeight.w700)),
          content: const Text('Hold the page flat, fill the frame, and avoid shadows for best reading.',
              style: TextStyle(fontSize: 15, color: C.ink2)),
          actions: [
            OutlinedButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add another page')),
            FilledButton(onPressed: () => Navigator.pop(c, false), child: const Text('Done — read pages')),
          ],
        ),
      );
      if (more != true) break;
    }
    return pages;
  } catch (e) {
    if (context.mounted) toast(context, 'The camera could not open. Check that CardioReg may use the camera in Android settings.');
    return null;
  }
}
