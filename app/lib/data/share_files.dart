import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Shares bytes through Android's share sheet (WhatsApp, Drive, email…). Old export files are cleaned first.
Future<void> shareBytes(Uint8List bytes, String fileName, String subject) async {
  final dir = Directory('${(await getTemporaryDirectory()).path}/exports');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  final f = File('${dir.path}/$fileName')..writeAsBytesSync(bytes);
  await Share.shareXFiles([XFile(f.path)], subject: subject);
}

/// Saves bytes with Android's "Save to" screen. Returns true when saved.
Future<bool> saveBytes(Uint8List bytes, String fileName) async {
  final path = await FilePicker.platform.saveFile(dialogTitle: 'Save $fileName', fileName: fileName, bytes: bytes);
  return path != null;
}
