import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../data/scan_parser.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'import.dart';

/// Scan printed pages with Google's on-device scanner, read the text on the tablet (no internet),
/// then review the values. Photos are deleted when the review closes. Returns the record written, or null.
Future<CaseRecord?> scanForm(BuildContext context, Person person, {CaseRecord? target}) async {
  final scanner = DocumentScanner(
    options: DocumentScannerOptions(
      mode: ScannerMode.full,
      pageLimit: 10,
      documentFormats: {DocumentFormat.jpeg},
      isGalleryImport: true,
    ),
  );
  List<String> images;
  try {
    final res = await scanner.scanDocument();
    images = List<String>.from(res.images ?? const <String>[]);
  } catch (e) {
    if (context.mounted && !'$e'.toLowerCase().contains('cancel')) toast(context, 'The scanner could not open: $e');
    return null;
  } finally {
    scanner.close();
  }
  if (images.isEmpty || !context.mounted) return null;

  void cleanUp() {
    for (final p in images) {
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
    for (final p in images) {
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
      scanImages: images,
      sourceLabel: 'the scan',
    ),
  ));
}
