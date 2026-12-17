// Where pages come from: Google's document scanner, the phone camera (fallback), Android's photo picker and
// file picker (images and PDFs). Every source hands back the page bytes and deletes its own temporary copies at
// once, so no unencrypted page stays on the tablet.

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

import '../model/capture_page.dart';
import '../processing/page_processor.dart';

/// One page arriving from a source, as an encoded image (JPEG or PNG).
class IncomingPage {
  const IncomingPage(this.bytes, this.source, {this.sourceName});
  final Uint8List bytes;
  final PageSource source;

  /// For the user only ("Labs_10Nov.pdf, page 5"); never sent to the reader.
  final String? sourceName;
}

/// Google's scanner could not start (for example Play services still downloading it).
class ScannerNotReady implements Exception {
  ScannerNotReady(this.details);
  final String details;
  @override
  String toString() => details;
}

/// Reads a page, then deletes the file if it is a temporary copy in this app's cache (pickers and the scanner
/// copy pages there). A file anywhere else is the user's own and is never deleted.
Future<Uint8List> _readAndDelete(String path) async {
  final f = File(path);
  try {
    return await f.readAsBytes();
  } finally {
    try {
      final cache = (await getTemporaryDirectory()).parent.path;
      if (f.absolute.path.startsWith(cache) && await f.exists()) await f.delete();
    } catch (e) {
      debugPrint('Could not delete a temporary page: $e');
    }
  }
}

class ScannerSource {
  const ScannerSource();

  /// Opens Google's scanner (crop and filters, no eraser). Returns [] when the user cancels.
  /// Throws [ScannerNotReady] when it cannot start, so the caller can offer the phone camera.
  Future<List<IncomingPage>> scan({int pageLimit = 20}) async {
    final scanner = DocumentScanner(
      options: DocumentScannerOptions(
        mode: ScannerMode.filter,
        pageLimit: pageLimit,
        documentFormats: {DocumentFormat.jpeg},
        isGalleryImport: false,
      ),
    );
    List<String> paths;
    try {
      final res = await scanner.scanDocument();
      paths = List<String>.from(res.images ?? const <String>[]);
    } catch (e) {
      if ('$e'.toLowerCase().contains('cancel')) return const [];
      throw ScannerNotReady('$e');
    } finally {
      scanner.close();
    }
    return [for (final p in paths) IncomingPage(await _readAndDelete(p), PageSource.scanner)];
  }
}

class CameraSource {
  const CameraSource();

  /// One photo with the phone's own camera (fallback when Google's scanner is not ready). Null when cancelled.
  Future<IncomingPage?> takeOne() async {
    final f = await ImagePicker().pickImage(source: ImageSource.camera, requestFullMetadata: false);
    if (f == null) return null;
    return IncomingPage(await _readAndDelete(f.path), PageSource.photo);
  }
}

class PhotosSource {
  const PhotosSource();

  /// Android's photo picker, several at once. [] when cancelled.
  Future<List<IncomingPage>> pick() async {
    final files = await ImagePicker().pickMultiImage(requestFullMetadata: false);
    return [
      for (final f in files) IncomingPage(await _readAndDelete(f.path), PageSource.photo, sourceName: f.name),
    ];
  }
}

/// A file the user chose: an image (one page) or a PDF (several).
class ChosenFile {
  const ChosenFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
  bool get isPdf => name.toLowerCase().endsWith('.pdf');
}

class FilesSource {
  const FilesSource({this.processor = const PageProcessor()});
  final PageProcessor processor;

  /// PDF pages are rendered at this resolution (lab: PDF_DPI 200).
  static const pdfDpi = 200;

  /// Android's file picker. [] when cancelled.
  Future<List<ChosenFile>> pick() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
      allowMultiple: true,
    );
    if (res == null) return const [];
    final out = <ChosenFile>[];
    for (final f in res.files) {
      final path = f.path;
      if (path == null) continue;
      out.add(ChosenFile(f.name, await _readAndDelete(path)));
    }
    return out;
  }

  /// Number of pages in a PDF, counted from its page objects; null when the file does not say (progress is then
  /// shown without a total).
  int? pageCount(ChosenFile pdf) {
    if (!pdf.isPdf) return 1;
    final text = latin1.decode(pdf.bytes, allowInvalid: true);
    final n = RegExp(r'/Type\s*/Page(?![a-zA-Z])').allMatches(text).length;
    return n > 0 ? n : null;
  }

  /// The pages of a file, one at a time (a PDF is split with Android's own PDF renderer; an image is one page).
  Stream<IncomingPage> pages(ChosenFile file) async* {
    if (!file.isPdf) {
      yield IncomingPage(file.bytes, PageSource.file, sourceName: file.name);
      return;
    }
    var n = 0;
    await for (final raster in Printing.raster(file.bytes, dpi: pdfDpi.toDouble())) {
      n++;
      final jpeg = await processor.jpegFromRgba(raster.pixels, raster.width, raster.height);
      yield IncomingPage(jpeg, PageSource.file, sourceName: '${file.name}, page $n');
    }
  }
}
