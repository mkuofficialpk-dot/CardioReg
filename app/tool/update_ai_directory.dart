// Makes assets/ai/directory.json from a downloaded copy of the public model directory.
//
//   curl -o api.json https://models.dev/api.json
//   dart run tool/update_ai_directory.dart api.json
import 'dart:convert';
import 'dart:io';

import 'package:cardioreg/ai/catalog/ai_catalog.dart';
import 'package:cardioreg/ai/catalog/ai_directory.dart';

void main(List<String> args) {
  final api = jsonDecode(File(args.first).readAsStringSync()) as Map<String, Object?>;
  final catalog = AiCatalog.parse(File(AiCatalog.providersAsset).readAsStringSync(), AiDirectory.empty);
  final when = args.length > 1 ? DateTime.parse(args[1]) : DateTime.now().toUtc();
  final d = AiDirectory.fromApi(api, when, known: catalog.knownDirectoryIds);
  File(AiCatalog.directoryAsset).writeAsStringSync(jsonEncode(d.toJson()));
  stdout.writeln('${d.entries.length} companies, ${d.entries.values.fold(0, (n, e) => n + e.photoModels.length)} models that read photos');
}
