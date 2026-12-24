// Adding, testing, refreshing and removing an AI, against a pretend Google.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cardioreg/ai/ai_controller.dart';
import 'package:cardioreg/ai/ai_tester.dart';
import 'package:cardioreg/ai/catalog/model_choice.dart';
import 'package:cardioreg/ai/model/ai_model.dart';
import 'package:cardioreg/ai/model/ai_provider.dart';
import 'package:cardioreg/ai/model/saved_ai.dart';
import 'package:cardioreg/ai/net/ai_client.dart';
import 'package:cardioreg/ai/net/ai_problem.dart';
import 'package:cardioreg/ai/sample_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fakes.dart';

const _key = 'good-key-1234';

void main() {
  late Directory folder;
  late FakeGemini google;
  late MemorySecrets secrets;
  late AiController c;
  var now = DateTime(2026, 12, 24, 9);

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('ai_test');
    google = FakeGemini();
    secrets = MemorySecrets();
    now = DateTime(2026, 12, 24, 9);
    c = controllerWith(google, secrets, folder, clock: () => now);
  });
  tearDown(() => folder.delete(recursive: true));

  SavedAi draft() => c.draft(c.catalog.builtInById('gemini')!);
  Future<void> addGemini() async {
    final r = await c.test(draft(), _key);
    await c.add(r.ai, _key, AiStatus.working);
  }

  group('testing a key', () {
    test('a good key passes, and the strongest free model reads the page', () async {
      final steps = <TestStep>[];
      final r = await c.test(draft(), _key, onStep: steps.add);
      expect(r.passed, isTrue);
      expect(r.score, 12);
      expect(google.asked, ['gemini-4-hydrogen']);
      expect(steps, [TestStep.connect, TestStep.page]);
      expect(c.ais, isEmpty, reason: 'a test saves nothing');
    });
    test('a wrong key, no internet', () async {
      expect((await c.test(draft(), 'wrong')).problem, AiProblem.badKey);
      google.offline = true;
      expect((await c.test(draft(), _key)).problem, AiProblem.offline);
    });
    test('a model this key may not use: the next one is tried', () async {
      google.broken['gemini-4-hydrogen'] = (429, 'Quota exceeded for metric: free_tier_requests, limit: 0, model: x');
      final r = await c.test(draft(), _key);
      expect(r.passed, isTrue);
      expect(google.asked, ['gemini-4-hydrogen', 'gemini-3.8-flash']);
      expect(ModelChoice.automatic(r.ai, PageKind.handwritten)!.id, 'gemini-3.8-flash');
    });
    test('the limit is used up', () async {
      google.broken['gemini-4-hydrogen'] = (429, 'Quota exceeded, limit: 20');
      expect((await c.test(draft(), _key)).problem, AiProblem.limit);
      expect(google.asked, hasLength(1));
    });
    test('a model that answers but reads badly does not pass', () async {
      google.broken['gemini-4-hydrogen'] = (200, jsonEncode({'candidates': [{'content': {'parts': [{'text': '{"age": 54, "hb": 99}'}]}}]}));
      final r = await c.test(draft(), _key);
      expect((r.problem, r.score), (AiProblem.cannotRead, 1));
    });
  });

  group('the key', () {
    test('is only in the secure store: not in the settings file, not in an address, not in an error', () async {
      await addGemini();
      expect(secrets.values, {'ai_key_gemini': _key});
      for (final f in folder.listSync().whereType<File>()) {
        expect(f.readAsStringSync().contains(_key), isFalse, reason: f.path);
      }
      expect(c.byId('gemini')!.keyEnd, '1234');
      expect(google.requests.any((r) => '${r.url}'.contains(_key)), isFalse);
      expect('${const AiException(AiProblem.badKey)}', 'AiException(badKey)');
    });
    test('a short key does not show its end', () async {
      await c.add(draft(), 'abc', AiStatus.untested);
      expect(c.byId('gemini')!.keyEnd, '••••');
    });
    test('is erased when the AI is removed', () async {
      await addGemini();
      await c.setReader(PageKind.printed, 'gemini');
      await c.remove(c.byId('gemini')!);
      expect([secrets.values, c.ais, c.readers], everyElement(isEmpty));
    });
    test('does not follow a redirect to another address', () async {
      final seen = <Uri>[];
      final client = AiClient(connect: () => MockClient((r) async {
            seen.add(r.url);
            expect(r.followRedirects, isFalse);
            return http.Response('', 302, headers: {'location': 'https://evil.example'});
          }));
      await expectLater(client.listModels(c.catalog.builtInById('openai')!, _key), throwsA(isA<AiException>().having((e) => e.problem, 'problem', AiProblem.notAnAi)));
      expect(seen.map((u) => u.host), ['api.openai.com']);
    });
    test('pasted with spaces and a line break', () => expect(AiController.tidyKey(' good-key\n-1234 '), _key));
  });

  test('everything is there again after the app was closed', () async {
    await addGemini();
    await c.update(c.byId('gemini')!.copyWith(plan: ModelPlan.both, picks: {PageKind.printed: 'gemini-4-neon'}));
    await c.setReader(PageKind.printed, 'gemini');
    final again = controllerWith(google, secrets, folder);
    await again.load();
    final a = again.ais.single;
    expect((a.status, a.plan, a.keyEnd, a.provider.host), (AiStatus.working, ModelPlan.both, '1234', 'generativelanguage.googleapis.com'));
    expect(ModelChoice.inUse(a, PageKind.printed)!.name, 'Gemini 4 Neon');
    expect(again.readers, {PageKind.printed: 'gemini'});
  });
  test('a damaged settings file counts as no AI', () async {
    File('${folder.path}/ai_settings.json').writeAsStringSync('{half');
    await c.load();
    expect(c.ais, isEmpty);
  });

  group('new models', () {
    test('Automatic takes a new one after it read the sample page', () async {
      await addGemini();
      google.models.insert(0, 'gemini-helium');
      final r = await c.refresh('gemini');
      expect([r.added, r.nowUsed], [['Gemini Helium'], 'Gemini Helium']);
      expect(google.asked.last, 'gemini-helium');
      expect(ModelChoice.automatic(c.byId('gemini')!, PageKind.handwritten)!.id, 'gemini-helium');
      expect(c.byId('gemini')!.newSince.keys, ['gemini-helium']);
    });
    test('one that reads badly is listed but not used', () async {
      await addGemini();
      google.models.insert(0, 'gemini-helium');
      google.broken['gemini-helium'] = (200, jsonEncode({'candidates': [{'content': {'parts': [{'text': 'I cannot help'}]}}]}));
      final r = await c.refresh('gemini');
      expect(r.nowUsed, isNull);
      expect(c.byId('gemini')!.models.first.id, 'gemini-helium');
      expect(ModelChoice.automatic(c.byId('gemini')!, PageKind.handwritten)!.id, 'gemini-4-hydrogen');
    });
    test('one that can’t be tried now is tried the next time', () async {
      await addGemini();
      google.models.insert(0, 'gemini-helium');
      google.broken['gemini-helium'] = (503, '');
      await c.refresh('gemini');
      expect(ModelChoice.automatic(c.byId('gemini')!, PageKind.handwritten)!.id, 'gemini-4-hydrogen');
      google.broken.clear();
      expect((await c.refresh('gemini')).added, isEmpty);
      expect(ModelChoice.automatic(c.byId('gemini')!, PageKind.handwritten)!.id, 'gemini-helium');
    });
    test('one the user picked themselves stays', () async {
      await addGemini();
      await c.update(c.byId('gemini')!.copyWith(picks: {PageKind.handwritten: 'gemini-3.8-flash'}));
      google.models.insert(0, 'gemini-helium');
      await c.refresh('gemini');
      expect(ModelChoice.inUse(c.byId('gemini')!, PageKind.handwritten)!.id, 'gemini-3.8-flash');
    });
    test('lists are refreshed by themselves after a day, not before', () async {
      await addGemini();
      final before = google.requests.length;
      await c.refreshOld();
      expect(google.requests.length, before);
      now = DateTime.now().add(const Duration(days: 2));
      await c.refreshOld();
      expect(google.requests.length, greaterThan(before));
    });
    test('a key that was deleted is noticed', () async {
      await addGemini();
      secrets.values['ai_key_gemini'] = 'deleted';
      expect((await c.refresh('gemini')).problem, AiProblem.badKey);
      expect(c.byId('gemini')!.status, AiStatus.badKey);
    });
  });

  group('the other kinds of AI', () {
    AiClient answering(Map<String, Object?> Function(http.Request) f, {List<http.Request>? seen}) => AiClient(
        connect: () => MockClient((r) async {
              seen?.add(r);
              return http.Response.bytes(utf8.encode(jsonEncode(f(r))), 200);
            }));
    final page = Uint8List.fromList([1, 2, 3]);

    test('OpenAI type', () async {
      final seen = <http.Request>[];
      final p = c.catalog.builtInById('mistral')!;
      final client = answering(
          (r) => r.method == 'GET'
              ? {'data': [{'id': 'a', 'capabilities': {'vision': true}}, {'id': 'b', 'capabilities': {'vision': false}}]}
              : {'choices': [{'message': {'content': 'hello'}}]},
          seen: seen);
      expect([for (final m in await client.listModels(p, _key)) (m.id, m.photos)], [('a', true), ('b', false)]);
      expect(await client.ask(p, _key, 'a', page, 'q'), 'hello');
      expect('${seen.last.url}', 'https://api.mistral.ai/v1/chat/completions');
      expect(seen.last.headers['authorization'], 'Bearer $_key');
      expect(seen.last.body, contains('data:image/jpeg;base64,AQID'));
    });
    test('OpenRouter: the key is checked on its own, prices come with the list', () async {
      final seen = <http.Request>[];
      final client = answering(
          (r) => r.url.path.endsWith('/key')
              ? {'data': <String, Object?>{}}
              : {'data': [{'id': 'x:free', 'name': 'X (free)', 'architecture': {'input_modalities': ['text', 'image'], 'output_modalities': ['text']}, 'pricing': {'prompt': '0', 'completion': '0.000002'}}]},
          seen: seen);
      final m = (await client.listModels(c.catalog.builtInById('openrouter')!, _key)).single;
      expect((m.photos, m.priceIn, m.priceOut), (true, 0, 2));
      expect([for (final r in seen) r.url.path], ['/api/v1/key', '/api/v1/models']);
    });
    test('Claude type, with a second part of the list', () async {
      final seen = <http.Request>[];
      final p = c.catalog.builtInById('claude')!;
      Map<String, Object?> model(String id, bool sees) => {'id': id, 'display_name': id, 'created_at': '2026-12-21T00:00:00Z', 'capabilities': {'image_input': {'supported': sees}}};
      final client = answering(
          (r) => r.method == 'POST'
              ? {'content': [{'type': 'thinking', 'thinking': 'x'}, {'type': 'text', 'text': 'hello'}]}
              : r.url.queryParameters['after_id'] == null
                  ? {'data': [model('one', true)], 'has_more': true, 'last_id': 'one'}
                  : {'data': [model('two', false)], 'has_more': false},
          seen: seen);
      expect([for (final m in await client.listModels(p, _key)) (m.id, m.photos)], [('one', true), ('two', false)]);
      expect(await client.ask(p, _key, 'one', page, 'q'), 'hello');
      expect(seen.last.headers['x-api-key'], _key);
      expect(seen.last.headers['anthropic-version'], '2023-06-01');
    });
    test('something that is not an AI', () async {
      final p = AiProvider(id: 'own_1', name: 'Mine', base: 'https://example.org/v1', wire: AiWire.openai, origin: AiOrigin.own);
      Matcher fails(AiProblem x) => throwsA(isA<AiException>().having((e) => e.problem, 'problem', x));
      await expectLater(AiClient(connect: () => MockClient((_) async => http.Response('<html>', 200))).listModels(p, _key), fails(AiProblem.notAnAi));
      await expectLater(answering((_) => {'hello': 1}).listModels(p, _key), fails(AiProblem.notAnAi));
      await expectLater(AiClient(connect: () => MockClient((_) async => http.Response('', 404))).listModels(p, _key), fails(AiProblem.notAnAi));
    });
  });

  test('what an error answer means', () {
    AiProblem of(int s, String b, {bool model = true}) => problemFrom(s, b, aboutModel: model).problem;
    expect(of(401, ''), AiProblem.badKey);
    expect(of(400, 'Your credit balance is too low to access the API'), AiProblem.noCredit);
    expect(of(429, 'insufficient_quota'), AiProblem.noCredit);
    expect(of(402, ''), AiProblem.noCredit);
    expect(of(429, 'Rate limit reached'), AiProblem.limit);
    expect(of(429, 'limit: 0, model'), AiProblem.modelUnavailable);
    expect(of(429, 'limit: 05'), AiProblem.limit);
    expect(of(404, ''), AiProblem.modelUnavailable);
    expect(of(400, 'this model does not support image input'), AiProblem.cannotRead);
    expect(of(529, ''), AiProblem.busy);
    expect(of(403, '', model: false), AiProblem.badKey);
    expect(problemFrom(429, '', aboutModel: true, retryAfter: '12').retryAfter, const Duration(seconds: 12));
  });

  test('scoring the sample page', () {
    expect(SamplePage.score(FakeGemini.rightAnswer), 12);
    expect(SamplePage.score('{"age": 54, "hb": 12.40, "bp": "128 / 76", "wbc": null}'), 3);
    expect(SamplePage.score('no json here'), 0);
    expect(SamplePage.score('{broken}'), 0);
  });
}
