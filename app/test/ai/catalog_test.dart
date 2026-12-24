// The rules for free, paid and Automatic, checked on the real model lists that ship with the app.

import 'package:cardioreg/ai/catalog/ai_directory.dart';
import 'package:cardioreg/ai/catalog/model_choice.dart';
import 'package:cardioreg/ai/model/ai_model.dart';
import 'package:cardioreg/ai/model/ai_provider.dart';
import 'package:cardioreg/ai/model/saved_ai.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  final catalog = realCatalog();

  /// An AI whose own list holds everything the directory knows about it.
  SavedAi all(String id, {ModelPlan plan = ModelPlan.free}) {
    final p = catalog.builtInById(id)!;
    final e = catalog.directory.entries[p.directoryId]!;
    final listed = [
      for (final m in e.photoModels.keys) AiModel(id: m, name: m),
      for (final m in e.textOnly) AiModel(id: m, name: m),
    ];
    return SavedAi(provider: p, keyEnd: '1234', addedAt: DateTime(2026), status: AiStatus.working, plan: plan, models: catalog.describe(p, listed));
  }

  String? hand(SavedAi a) => ModelChoice.automatic(a, PageKind.handwritten)?.name;
  String? print(SavedAi a) => ModelChoice.automatic(a, PageKind.printed)?.name;

  group('Automatic', () {
    test('free Gemini: the strongest free one for handwriting, the next for print', () {
      expect(hand(all('gemini')), 'Gemini Helium');
      expect(print(all('gemini')), 'Gemini 3.8 Flash');
    });
    test('paid Gemini never picks a free one', () {
      final a = all('gemini', plan: ModelPlan.paid);
      expect(hand(a), 'Gemini 4 Neon');
      expect(ModelChoice.ranked(a).every((m) => m.free != true), isTrue);
    });
    test('both: a free one still goes first', () => expect(hand(all('gemini', plan: ModelPlan.both)), 'Gemini Helium'));
    test('Claude has no free one: the best, and a much cheaper one for print', () {
      final a = all('claude', plan: ModelPlan.both);
      expect(hand(a), 'Claude Fable 5.2');
      expect(print(a), 'Claude Sonnet 5.6');
    });
    test('ChatGPT: newest of its strongest family, no special versions', () {
      final a = all('openai', plan: ModelPlan.both);
      expect(hand(a), 'GPT-6.3 Astra');
      expect(print(a), 'GPT-6.2 Sol');
    });
    test('one model only: it reads both', () {
      expect(hand(all('groq')), isNotNull);
      expect(print(all('groq')), hand(all('groq')));
    });
    test('a model that is being switched off is never picked', () {
      for (final p in catalog.builtIn) {
        expect(ModelChoice.ranked(all(p.id, plan: ModelPlan.both)).any((m) => m.retiring), isFalse, reason: p.id);
      }
    });
    test('the user’s choice wins, until that model is gone', () {
      final a = all('gemini').copyWith(picks: {PageKind.handwritten: 'gemini-3.6-flash'});
      expect(ModelChoice.inUse(a, PageKind.handwritten)!.id, 'gemini-3.6-flash');
      final gone = a.copyWith(models: [for (final m in a.models) if (m.id != 'gemini-3.6-flash') m]);
      expect(ModelChoice.inUse(gone, PageKind.handwritten)!.name, 'Gemini Helium');
    });
  });

  group('model list', () {
    test('only models that read photos, newest first, retiring last', () {
      final models = all('gemini').models;
      expect(models.any((m) => m.photos == false), isFalse);
      expect(models.first.name, 'Gemini Helium');
      final firstRetiring = models.indexWhere((m) => m.retiring);
      expect(models.sublist(firstRetiring).every((m) => m.retiring), isTrue);
    });
    test('a model nobody knows yet is shown as not known, never guessed', () {
      final p = catalog.builtInById('gemini')!;
      final listed = [const AiModel(id: 'gemini-9-neon', name: 'Gemini 9 Neon'), const AiModel(id: 'gemini-9-tts', name: 'Gemini 9 TTS')];
      final models = catalog.describe(p, listed);
      expect(models.single.id, 'gemini-9-neon');
      expect(models.single.free, isNull);
      expect(models.single.photos, isNull);
      expect(catalog.isMissing(p, listed), isTrue);
    });
    test('OpenRouter: free means a price of zero', () {
      final m = catalog.describe(catalog.builtInById('openrouter')!, const [
        AiModel(id: 'a/b:free', name: 'B (free)', photos: true, priceIn: 0, priceOut: 0),
        AiModel(id: 'a/b', name: 'B', photos: true, priceIn: 1, priceOut: 2),
      ]);
      expect({for (final x in m) x.id: x.free}, {'a/b:free': true, 'a/b': false});
      expect(m.first.name, 'B');
    });
  });

  group('who reads what', () {
    test('a paid AI is used only when there is no free one', () {
      final gemini = all('gemini'), claude = all('claude', plan: ModelPlan.both);
      final plan = ReadingPlan.of([claude, gemini], const {});
      expect([plan.handwritten!.id, plan.printed!.id, plan.second!.id], ['gemini', 'gemini', 'claude']);
      expect(ReadingPlan.of([claude], const {}).handwritten!.id, 'claude');
    });
    test('two free AIs share the work; the second reader is never the first', () {
      final plan = ReadingPlan.of([all('gemini'), all('groq')], const {});
      expect([plan.handwritten!.id, plan.printed!.id, plan.second!.id], ['gemini', 'groq', 'groq']);
      final chosen = ReadingPlan.of([all('gemini'), all('groq')], const {PageKind.handwritten: 'groq'});
      expect([chosen.handwritten!.id, chosen.second!.id], ['groq', 'gemini']);
    });
    test('an AI whose key stopped working reads nothing', () {
      final plan = ReadingPlan.of([all('gemini').copyWith(status: AiStatus.badKey)], const {PageKind.handwritten: 'gemini'});
      expect(plan.handwritten, isNull);
    });
  });

  group('finding an AI', () {
    test('by name, company or country', () {
      expect(catalog.searchBuiltIn('anthropic').single.name, 'Claude');
      expect([for (final p in catalog.searchDirectory('chinese')) p.name], containsAll(['DeepSeek', 'Qwen', 'Kimi', 'Z.ai', 'MiniMax']));
      expect(catalog.searchDirectory('zebra'), isEmpty);
    });
    test('every address in the directory is secure', () {
      for (final p in catalog.searchDirectory('', limit: 1000)) {
        expect(checkAddress(p.base).base, p.base, reason: p.name);
      }
      expect(catalog.searchDirectory('', limit: 1000).length, greaterThan(200));
    });
    test('a directory entry without a secure address is left out', () {
      Map<String, Object?> company(String api) => {
            'name': 'X', 'npm': '@ai-sdk/openai-compatible', 'api': api, //
            'models': {
              'm': {'id': 'm', 'name': 'M', 'modalities': {'input': ['text', 'image'], 'output': ['text']}},
            },
          };
      final d = AiDirectory.fromApi({
        'good': company('https://a.com/v1/'),
        'plain': company('http://a.com/v1'),
        'local': company('http://127.0.0.1:1234/v1'),
        'template': company(r'https://${HOST}/v1'),
        'odd': 'text',
      }, DateTime(2026), known: {});
      expect(d.entries.keys, ['good']);
      expect(d.entries['good']!.base, 'https://a.com/v1');
    });
  });

  test('typed addresses', () {
    expect(checkAddress(' https://ai.example.org/v1/ ').base, 'https://ai.example.org/v1');
    expect(checkAddress('http://ai.example.org/v1').problem, contains('isn’t secure'));
    for (final bad in ['ai.example.org', 'https://', 'https://localhost', 'https://a b.org', 'https://me:pw@a.org', 'https://a.org/?x=1', 'ftp://a.org']) {
      expect(checkAddress(bad).base, isNull, reason: bad);
    }
  });
}
