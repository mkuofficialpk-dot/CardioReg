// How each kind of AI wants to be asked, and how it answers. No network here.

import '../model/ai_model.dart';
import '../model/ai_provider.dart';

abstract class WireFormat {
  const WireFormat();
  static WireFormat of(AiWire w) => switch (w) {
        AiWire.openai => const _OpenAi(),
        AiWire.anthropic => const _Anthropic(),
        AiWire.gemini => const _Gemini(),
      };

  Map<String, String> headers(String key);
  String get listPath;

  /// The models on this part of the list, and the path of the next part if there is one.
  (List<AiModel>, String?) models(Map<String, Object?> body);
  String askPath(String model);
  /// [schema] is the form the answer must have. It is always in the words too; AIs that can hold a model to a form are
  /// also told here. [extra]: the AI's own settings.
  Map<String, Object?> question(String model, String jpegBase64, String text, {Map<String, Object?>? schema, Map<String, Object?> extra = const {}});
  String answer(Map<String, Object?> body);
}

double? _price(Object? perToken) {
  final v = double.tryParse('$perToken');
  return v == null || v < 0 ? null : double.parse((v * 1e6).toStringAsFixed(4));
}

class _OpenAi extends WireFormat {
  const _OpenAi();

  @override
  Map<String, String> headers(String key) => {'authorization': 'Bearer $key'};
  @override
  String get listPath => '/models';

  @override
  (List<AiModel>, String?) models(Map<String, Object?> body) => (
        [for (final m in (body['data'] as List).cast<Map<String, Object?>>()) _model(m)],
        null,
      );

  AiModel _model(Map<String, Object?> m) {
    final id = m['id'] as String;
    final takes = (m['architecture'] as Map?)?['input_modalities'] as List?; // OpenRouter
    final gives = (m['architecture'] as Map?)?['output_modalities'] as List?;
    final can = m['capabilities']; // Mistral
    final price = m['pricing'];
    final created = m['created'];
    return AiModel(
      id: id,
      name: m['name'] as String? ?? id,
      photos: takes != null
          ? takes.contains('image') && (gives == null || (gives.length == 1 && gives.single == 'text'))
          : can is Map
              ? can['vision'] as bool?
              : null,
      priceIn: price is Map ? _price(price['prompt']) : null,
      priceOut: price is Map ? _price(price['completion']) : null,
      released: created is int && created > 0 ? DateTime.fromMillisecondsSinceEpoch(created * 1000, isUtc: true) : null,
    );
  }

  @override
  String askPath(String model) => '/chat/completions';

  @override
  Map<String, Object?> question(String model, String jpegBase64, String text, {Map<String, Object?>? schema, Map<String, Object?> extra = const {}}) => {
        'model': model,
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': text},
              {
                'type': 'image_url',
                'image_url': {'url': 'data:image/jpeg;base64,$jpegBase64'},
              },
            ],
          },
        ],
        if (schema != null) 'response_format': {'type': 'json_object'},
        ...extra,
      };

  @override
  String answer(Map<String, Object?> body) {
    final content = (((body['choices'] as List).first as Map)['message'] as Map)['content'];
    if (content is List) return [for (final c in content) if (c is Map && c['text'] is String) c['text']].join();
    return content as String? ?? '';
  }
}

class _Anthropic extends WireFormat {
  const _Anthropic();

  @override
  Map<String, String> headers(String key) => {'x-api-key': key, 'anthropic-version': '2023-06-01'};
  @override
  String get listPath => '/models?limit=1000';

  @override
  (List<AiModel>, String?) models(Map<String, Object?> body) => (
        [
          for (final m in (body['data'] as List).cast<Map<String, Object?>>())
            AiModel(
              id: m['id'] as String,
              name: m['display_name'] as String? ?? m['id'] as String,
              photos: ((m['capabilities'] as Map?)?['image_input'] as Map?)?['supported'] as bool?,
              released: DateTime.tryParse(m['created_at'] as String? ?? ''),
            ),
        ],
        body['has_more'] == true ? '$listPath&after_id=${Uri.encodeQueryComponent(body['last_id'] as String)}' : null,
      );

  @override
  String askPath(String model) => '/messages';

  @override
  Map<String, Object?> question(String model, String jpegBase64, String text, {Map<String, Object?>? schema, Map<String, Object?> extra = const {}}) => {
        'model': model,
        'max_tokens': 16000,
        'messages': [
          {
            'role': 'user',
            'content': [
              {
                'type': 'image',
                'source': {'type': 'base64', 'media_type': 'image/jpeg', 'data': jpegBase64},
              },
              {'type': 'text', 'text': text},
            ],
          },
        ],
        ...extra,
      };

  @override
  String answer(Map<String, Object?> body) =>
      [for (final c in body['content'] as List) if (c is Map && c['type'] == 'text') c['text'] as String].join();
}

class _Gemini extends WireFormat {
  const _Gemini();

  @override
  Map<String, String> headers(String key) => {'x-goog-api-key': key};
  @override
  String get listPath => '/models?pageSize=1000';

  @override
  (List<AiModel>, String?) models(Map<String, Object?> body) {
    final next = body['nextPageToken'] as String?;
    return (
      [
        for (final m in (body['models'] as List).cast<Map<String, Object?>>())
          if ((m['supportedGenerationMethods'] as List?)?.contains('generateContent') ?? false)
            AiModel(
              id: (m['name'] as String).replaceFirst('models/', ''),
              name: m['displayName'] as String? ?? (m['name'] as String).replaceFirst('models/', ''),
            ),
      ],
      next == null || next.isEmpty ? null : '$listPath&pageToken=${Uri.encodeQueryComponent(next)}',
    );
  }

  @override
  String askPath(String model) => '/models/${Uri.encodeComponent(model)}:generateContent';

  @override
  Map<String, Object?> question(String model, String jpegBase64, String text, {Map<String, Object?>? schema, Map<String, Object?> extra = const {}}) => {
        'contents': [
          {
            'role': 'user',
            'parts': [
              {
                'inline_data': {'mime_type': 'image/jpeg', 'data': jpegBase64},
              },
              {'text': text},
            ],
          },
        ],
        if (schema != null) 'generationConfig': {'responseMimeType': 'application/json', 'responseSchema': _form(schema)},
        ...extra,
      };

  /// Google writes the types in capitals, "may be empty" as its own word, and keeps the order only when told.
  static Object? _form(Object? node) {
    if (node is! Map) return node;
    final type = node['type'];
    final properties = node['properties'];
    return {
      for (final e in node.entries)
        if (!const {'type', 'properties', 'items'}.contains(e.key)) e.key as String: e.value,
      'type': '${type is List ? type.firstWhere((t) => t != 'null') : type}'.toUpperCase(),
      if (type is List && type.contains('null')) 'nullable': true,
      if (properties is Map) ...{
        'properties': {for (final e in properties.entries) e.key as String: _form(e.value)},
        'propertyOrdering': [...properties.keys],
      },
      if (node.containsKey('items')) 'items': _form(node['items']),
    };
  }

  @override
  String answer(Map<String, Object?> body) {
    final candidates = body['candidates'] as List?;
    if (candidates == null || candidates.isEmpty) return '';
    final parts = ((candidates.first as Map)['content'] as Map?)?['parts'] as List? ?? const [];
    return [for (final p in parts) if (p is Map && p['thought'] != true && p['text'] is String) p['text']].join();
  }
}
