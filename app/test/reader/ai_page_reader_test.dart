// From a covered page to its values, over a pretend internet with three AIs. No real AI is asked and no real key is used.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cardioreg/ai/ai_controller.dart';
import 'package:cardioreg/ai/model/ai_model.dart';
import 'package:cardioreg/ai/model/saved_ai.dart';
import 'package:cardioreg/ai/net/ai_client.dart';
import 'package:cardioreg/ai/store/ai_store.dart';
import 'package:cardioreg/capture/model/capture_section.dart';
import 'package:cardioreg/capture/model/page_cover.dart';
import 'package:cardioreg/capture/model/read_job.dart';
import 'package:cardioreg/capture/model/section_read.dart';
import 'package:cardioreg/capture/reading/covered_page.dart';
import 'package:cardioreg/capture/reading/page_reader.dart';
import 'package:cardioreg/capture/reading/read_result.dart';
import 'package:cardioreg/capture/reading/route_policy.dart';
import 'package:cardioreg/fields.dart';
import 'package:cardioreg/reader/ai_page_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../ai/fakes.dart';
import '../capture/cover_fakes.dart';

const _labs = '{"fields": [{"key": "hb", "value": "11.8", "as_written": "Hb 11.8", "box": [10, 10, 20, 90]}]}';
String _icu(String urine) => jsonEncode({
      'icu': {
        'sheet_date': '05/12/2026',
        'readings': [{'t': '08:00', 'hr': '90', 'urine': urine}],
      },
    });
const _check = '{"date": "05/12/2026", "hours": [["08:00", "90", null, null, null, null, null, null, "50", null]], "drugs": []}';

/// Answers per company; a list is used up one by one, the last one stays.
class _Internet {
  final Map<String, List<Object>> answers = {};
  final List<http.Request> asked = [];

  http.Client client() => MockClient((r) async {
        asked.add(r);
        final host = r.url.host;
        final name = host.contains('google') ? 'gemini' : host.contains('mistral') ? 'mistral' : 'groq';
        final list = answers[name] ?? const [''];
        final next = list.length > 1 ? list.removeAt(0) : list.first;
        if (next is Exception) throw next;
        if (next is (int, String)) return http.Response(next.$2, next.$1);
        return http.Response.bytes(
            utf8.encode(jsonEncode(name == 'gemini'
                ? {'candidates': [{'content': {'parts': [{'text': next}]}}]}
                : {'choices': [{'message': {'content': next}}]})),
            200);
      });

  List<String> get models => [
        for (final r in asked)
          r.url.host.contains('google') ? r.url.pathSegments.last.split(':').first : (jsonDecode(r.body) as Map)['model'] as String,
      ];
}

void main() {
  setUpAll(() => Fields.loadFromString(File('assets/fields.json').readAsStringSync()));

  late Directory dir;
  late _Internet net;
  late AiController ai;
  late AiPageReader reader;
  late DateTime now;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('page_reader');
    net = _Internet();
    now = DateTime.utc(2026, 12, 24, 9);
    ai = AiController(realCatalog(), AiStore(MemorySecrets(), dir), AiClient(connect: net.client), sample: () async => Uint8List(0));
    reader = AiPageReader(open: () async => ai, loadAsset: (p) => File(p).readAsString(), clock: () => now);
  });
  tearDown(() => dir.delete(recursive: true));

  Future<void> add(String id, List<String> models) => ai.add(
      SavedAi(
        provider: ai.catalog.builtInById(id)!,
        keyEnd: '',
        addedAt: now,
        models: [
          for (final (i, m) in models.indexed)
            AiModel(id: m, name: m, family: m, photos: true, free: true, priceOut: 10.0 - i, released: DateTime(2026, 11)),
        ],
      ),
      'key-of-$id-1234',
      AiStatus.working);

  Future<PageOutcome> read(CaptureSection s, {ReadTier? tier, bool Function()? cancelled}) async {
    final route = RoutePolicy.builtIn.route(s == CaptureSection.icu ? 'icu' : 'printed')!;
    final page = await CoveredPage.make(Uint8List.fromList([1, 2, 3]), const PageCover([], checked: true), alone: false, painter: const NoPainter());
    return reader.read(PageRequest(section: s, page: page!, route: route, tier: tier ?? route.tier), cancelled: cancelled);
  }

  ReadResult values(PageOutcome o) => ReadResult.from((o as PageRead).answer.result);

  test('without an AI nothing is sent and the section says what to do', () async {
    expect(await reader.isSetUp, isFalse);
    expect(((await read(CaptureSection.labs)) as PageFailed).failure, ReadFailure.notSetUp);
    expect(net.asked, isEmpty);
  });

  test('a printed page: one question, with the form of the answer, to the model for print', () async {
    await add('gemini', ['strong', 'quick']);
    net.answers['gemini'] = [_labs];
    expect(await reader.isSetUp, isTrue);
    final r = values(await read(CaptureSection.labs));
    expect(r.values, {'hb': 11.8});
    expect(net.models, ['quick']);
    final body = jsonDecode(net.asked.single.body) as Map;
    final config = body['generationConfig'] as Map;
    expect(config['responseMimeType'], 'application/json');
    expect((config['responseSchema'] as Map)['type'], 'OBJECT');
    expect(net.asked.single.headers['x-goog-api-key'], 'key-of-gemini-1234');
    expect(net.asked.single.url.toString(), isNot(contains('key-of')));
  });

  test('the strongest model reads handwriting', () async {
    await add('gemini', ['strong', 'quick']);
    net.answers['gemini'] = [_labs];
    await read(CaptureSection.history, tier: ReadTier.strong);
    expect(net.models, ['strong']);
  });

  test('used up or busy: the next AI reads the page, and the first is left alone for a while', () async {
    await add('gemini', ['strong']);
    await add('mistral', ['pixtral']);
    net.answers['gemini'] = [(429, 'quota')];
    net.answers['mistral'] = [_labs];
    expect(values(await read(CaptureSection.labs, tier: ReadTier.strong)).values, {'hb': 11.8});
    expect(net.models, ['strong', 'pixtral']);
    expect(ai.byId('gemini')!.status, AiStatus.limit, reason: 'Settings shows it');

    await read(CaptureSection.labs, tier: ReadTier.strong);
    expect(net.models, ['strong', 'pixtral', 'pixtral'], reason: 'the first one is resting');

    now = now.add(const Duration(minutes: 2));
    net.answers['gemini'] = [_labs];
    await read(CaptureSection.labs, tier: ReadTier.strong);
    expect(net.models.last, 'strong');
    expect(ai.byId('gemini')!.status, AiStatus.working);
  });

  test('every AI busy: the queue is told how long to wait', () async {
    await add('gemini', ['strong']);
    net.answers['gemini'] = [(503, 'overloaded')];
    final first = await read(CaptureSection.labs) as PageFailed;
    expect((first.failure, first.retryAfter), (ReadFailure.busy, const Duration(seconds: 30)));
    now = now.add(const Duration(seconds: 10));
    final second = await read(CaptureSection.labs) as PageFailed;
    expect((second.failure, second.retryAfter), (ReadFailure.busy, const Duration(seconds: 20)));
    expect(net.asked, hasLength(1), reason: 'a resting AI is not asked');
  });

  test('no internet, a refused key, no credit', () async {
    await add('gemini', ['strong']);
    net.answers['gemini'] = [const SocketException('no')];
    expect(((await read(CaptureSection.labs)) as PageFailed).failure, ReadFailure.offline);
    net.answers['gemini'] = [(401, '{}')];
    final refused = await read(CaptureSection.labs) as PageFailed;
    expect((refused.failure, refused.message), (ReadFailure.other, 'Gemini no longer accepts its key'));
    expect(ai.byId('gemini')!.status, AiStatus.badKey);
    expect(((await read(CaptureSection.labs)) as PageFailed).failure, ReadFailure.notSetUp, reason: 'no AI is left');
  });

  test('an answer that can\'t be used is asked for once more, then the next AI', () async {
    await add('gemini', ['strong']);
    await add('mistral', ['pixtral']);
    net.answers['gemini'] = ['I am sorry', '{"fields": [{"key": "h'];
    net.answers['mistral'] = [_labs];
    expect(values(await read(CaptureSection.labs, tier: ReadTier.strong)).values, {'hb': 11.8});
    expect(net.models, ['strong', 'strong', 'pixtral']);
  });

  test('a model that can\'t be held to a form is asked in words, and that is remembered', () async {
    await add('groq', ['llama']);
    net.answers['groq'] = [(400, 'unknown field reasoning_effort'), _labs];
    expect(values(await read(CaptureSection.labs)).values, {'hb': 11.8});
    await read(CaptureSection.labs);
    final bodies = [for (final r in net.asked) jsonDecode(r.body) as Map];
    expect([for (final b in bodies) b.containsKey('response_format')], [true, false, false]);
    expect([for (final b in bodies) b.containsKey('reasoning_effort')], [true, false, false]);
    expect(jsonEncode(bodies.last), contains('JSON schema'), reason: 'the form is always in the words');
  });

  test('an ICU sheet: another company\'s AI reads the numbers again', () async {
    await add('gemini', ['strong']);
    await add('mistral', ['pixtral']);
    net.answers['gemini'] = [_icu('50')];
    net.answers['mistral'] = [_check];
    expect(values(await read(CaptureSection.icu)).icuRows.single.status, Evidence.green);
    net.answers['gemini'] = [_icu('500')];
    final r = values(await read(CaptureSection.icu)).icuRows.single;
    expect(r.status, Evidence.red);
    expect(r.cells['urine'], ['Mistral read urine 50']);
    expect(net.models, ['strong', 'pixtral', 'strong', 'pixtral']);
  });

  test('no second AI, or it fails: the values stay to check, and it says so', () async {
    await add('gemini', ['strong']);
    net.answers['gemini'] = [_icu('50')];
    var r = values(await read(CaptureSection.icu));
    expect((r.icuRows.single.status, r.warnings.single), (Evidence.amber, 'Only one AI is added, so no second AI checked this ICU sheet.'));
    await add('mistral', ['pixtral']);
    net.answers['mistral'] = [(503, '')];
    r = values(await read(CaptureSection.icu));
    expect((r.icuRows.single.status, r.warnings.single), (Evidence.amber, 'The second AI could not check this ICU sheet now.'));
  });

  test('the second try goes to another AI; without one the first answer stays', () async {
    await add('gemini', ['strong']);
    expect(((await read(CaptureSection.labs, tier: ReadTier.strongOther)) as PageFailed).failure, ReadFailure.other);
    expect(net.asked, isEmpty);
    await add('mistral', ['pixtral']);
    net.answers['mistral'] = [_labs];
    await read(CaptureSection.labs, tier: ReadTier.strongOther);
    expect(net.models, ['pixtral']);
  });

  test('stopped by the user before it was sent: nothing is sent', () async {
    await add('gemini', ['strong']);
    expect(await read(CaptureSection.labs, cancelled: () => true), isA<PageFailed>());
    expect(net.asked, isEmpty);
  });
}
