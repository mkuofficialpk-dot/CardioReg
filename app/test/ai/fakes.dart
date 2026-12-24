import 'dart:convert';
import 'dart:io';

import 'package:cardioreg/ai/ai_controller.dart';
import 'package:cardioreg/ai/catalog/ai_catalog.dart';
import 'package:cardioreg/ai/catalog/ai_directory.dart';
import 'package:cardioreg/ai/net/ai_client.dart';
import 'package:cardioreg/ai/sample_page.dart';
import 'package:cardioreg/ai/store/ai_store.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The real providers file and the real directory that ship with the app.
AiCatalog realCatalog() => AiCatalog.parse(
      File(AiCatalog.providersAsset).readAsStringSync(),
      AiDirectory.fromJson(jsonDecode(File(AiCatalog.directoryAsset).readAsStringSync()) as Map<String, Object?>),
    );

class MemorySecrets implements SecretStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String name) async => values[name];
  @override
  Future<void> write(String name, String value) async => values[name] = value;
  @override
  Future<void> delete(String name) async => values.remove(name);
}

/// A pretend Google: lists [models] and reads the sample page, for the key "good-key-1234".
class FakeGemini {
  List<String> models = ['gemini-4-hydrogen', 'gemini-3.8-flash', 'gemini-4-neon', 'gemini-3.5-flash', 'gemini-3.8-flash-tts'];

  /// Status and body for a model, instead of a right answer.
  final Map<String, (int, String)> broken = {};
  bool offline = false;
  final List<http.BaseRequest> requests = [];

  static String get rightAnswer => jsonEncode(SamplePage.values);

  http.Client client() => MockClient((r) async {
        requests.add(r);
        if (offline) throw const SocketException('no internet');
        if (r.headers['x-goog-api-key'] != 'good-key-1234') return http.Response('{"error":{"message":"API key not valid. Please pass a valid API key."}}', 400);
        if (r.method == 'GET') {
          return http.Response(
              jsonEncode({
                'models': [
                  for (final m in models) {'name': 'models/$m', 'displayName': m, 'supportedGenerationMethods': ['generateContent']},
                  {'name': 'models/text-embedding', 'supportedGenerationMethods': ['embedContent']},
                ],
              }),
              200);
        }
        final model = r.url.pathSegments.last.split(':').first;
        final bad = broken[model];
        if (bad != null) return http.Response(bad.$2, bad.$1);
        return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': 'thinking about it', 'thought': true},
                      {'text': '```json\n$rightAnswer\n```'},
                    ],
                  },
                },
              ],
            }),
            200);
      });

  List<String> get asked => [for (final r in requests) if (r.method == 'POST') r.url.pathSegments.last.split(':').first];
}

AiController controllerWith(FakeGemini google, MemorySecrets secrets, Directory folder, {DateTime Function()? clock}) => AiController(
      realCatalog(),
      AiStore(secrets, folder),
      AiClient(connect: google.client),
      sample: () async => Uint8List.fromList([1, 2, 3]),
      clock: clock,
    );
