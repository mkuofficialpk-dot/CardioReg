import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../data/scan_parser.dart';
import '../domain/domain.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../features/import_review/import_screen.dart';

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
    _lastError = '$e';
    cleanUp();
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
      final again = await showOptionSheet<bool>(
        context,
        title: 'Couldn’t read the pages',
        message: 'Nothing was saved and the photos were deleted. Try again — and if it keeps happening, '
            'use Import from Claude for this file.',
        options: const [SheetOption(true, Icons.refresh, 'Try again', primary: true)],
        cancel: 'Close',
        footer: _detailsButton(context),
      );
      if (again == true && context.mounted) return scanForm(context, person, target: target);
    }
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
  final choice = await showOptionSheet<String>(
    context,
    title: 'Use the camera instead',
    message: 'Google’s scanner isn’t ready on this device yet — Google Play services may need an update. '
        'You can photograph the pages instead. The text is still read on this tablet.',
    options: const [
      SheetOption('camera', Icons.photo_camera_outlined, 'Take photos of the pages',
          note: 'One page at a time', primary: true),
      SheetOption('gallery', Icons.photo_library_outlined, 'Choose photos you already took'),
    ],
    footer: _detailsButton(context),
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
      final more = await showOptionSheet<bool>(
        context,
        title: 'Page ${pages.length} added',
        message: 'Tip: hold the page flat, fill the frame, and avoid shadows for the best reading.',
        options: [
          SheetOption(false, Icons.check_circle_outline,
              'Read ${pages.length} ${pages.length == 1 ? 'page' : 'pages'} now', primary: true),
          const SheetOption(true, Icons.add_a_photo_outlined, 'Add another page'),
        ],
        cancel: 'Discard pages',
      );
      if (more == null) {
        for (final p in pages) {
          try {
            File(p).deleteSync();
          } catch (_) {}
        }
        return null;
      }
      if (more != true) break;
    }
    return pages;
  } catch (e) {
    _lastError = '$e';
    if (context.mounted) toast(context, 'The camera could not open. Allow camera access for CardioReg in Android settings.');
    return null;
  }
}

/// Small "copy details" link: technical text is never shown on screen, only copied for the developer.
Widget? _detailsButton(BuildContext context) {
  final e = _lastError;
  if (e == null) return null;
  return Center(
    child: TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: C.ink3),
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: e));
        if (context.mounted) toast(context, 'Error details copied. Paste them to the developer.');
      },
      icon: const Icon(Icons.copy, size: 18),
      label: const Text('Copy error details for the developer'),
    ),
  );
}
