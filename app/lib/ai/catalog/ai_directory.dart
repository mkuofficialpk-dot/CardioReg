// The public list of AI companies and their models (models.dev, open source, MIT licence). A copy ships with the
// app, so searching works without internet; a newer one is downloaded when it is needed. Downloading it sends
// nothing about the user, their keys or their patients.
//
// Only what the app uses is kept: companies with a secure address, and which of their models read photos.

import '../model/ai_model.dart';
import '../model/ai_provider.dart';

class DirectoryEntry {
  const DirectoryEntry({required this.id, required this.name, required this.base, required this.wire, required this.photoModels, required this.textOnly});
  final String id, name;

  /// Empty when the directory does not know the address (the built-in providers file does).
  final String base;
  final AiWire wire;
  final Map<String, AiModel> photoModels;

  /// Models that are known, but can't read photos.
  final Set<String> textOnly;
}

class AiDirectory {
  const AiDirectory(this.generated, this.entries);
  static const empty = AiDirectory(null, {});
  static const url = 'https://models.dev/api.json';

  final DateTime? generated;
  final Map<String, DirectoryEntry> entries;

  /// Reads the app's own short form.
  factory AiDirectory.fromJson(Map<String, Object?> j) => AiDirectory(DateTime.tryParse(j['generated'] as String? ?? ''), {
        for (final e in (j['providers'] as Map<String, Object?>).entries) e.key: _entry(e.key, e.value as Map<String, Object?>),
      });

  static DirectoryEntry _entry(String id, Map<String, Object?> j) => DirectoryEntry(
        id: id,
        name: j['name'] as String,
        base: j['base'] as String? ?? '',
        wire: AiWire.fromId(j['wire']),
        photoModels: {
          for (final m in (j['photos'] as List).cast<Map<String, Object?>>()) m['id'] as String: AiModel.fromJson({...m, 'p': true}),
        },
        textOnly: {...(j['text'] as List).cast<String>()},
      );

  Map<String, Object?> toJson() => {
        'generated': generated?.toIso8601String(),
        'providers': {
          for (final e in entries.values)
            e.id: {
              'name': e.name,
              'base': e.base,
              'wire': e.wire.id,
              'photos': [for (final m in e.photoModels.values) m.toJson()..remove('p')],
              'text': [...e.textOnly],
            },
        },
      };

  /// Reads the directory's own format (api.json). [known]: ids to keep even without an address.
  factory AiDirectory.fromApi(Map<String, Object?> api, DateTime generated, {required Set<String> known}) {
    final out = <String, DirectoryEntry>{};
    for (final MapEntry(key: id, value: raw) in api.entries) {
      if (raw is! Map<String, Object?>) continue;
      final models = raw['models'];
      final address = (raw['api'] as String? ?? '').replaceFirst(RegExp(r'/+$'), '');
      final usable = !address.contains(r'$') && checkAddress(address).base != null;
      if (models is! Map<String, Object?> || (!usable && !known.contains(id))) continue;
      final photos = <String, AiModel>{};
      final text = <String>{};
      for (final m in models.values.whereType<Map<String, Object?>>()) {
        final model = _photoModel(m);
        if (model != null) {
          photos[model.id] = model;
        } else if (m['id'] is String) {
          text.add(m['id'] as String);
        }
      }
      if (photos.isEmpty) continue;
      out[id] = DirectoryEntry(
        id: id,
        name: raw['name'] as String? ?? id,
        base: usable ? address : '',
        wire: raw['npm'] == '@ai-sdk/anthropic' ? AiWire.anthropic : AiWire.openai,
        photoModels: photos,
        textOnly: text,
      );
    }
    return AiDirectory(generated, out);
  }

  /// A model that takes photos and answers in plain text, or null.
  static AiModel? _photoModel(Map<String, Object?> m) {
    final modes = m['modalities'];
    if (modes is! Map || m['id'] is! String) return null;
    final takes = modes['input'], gives = modes['output'];
    if (takes is! List || gives is! List || !takes.contains('image') || gives.length != 1 || gives.single != 'text') return null;
    if (m['type'] != null && m['type'] != 'chat') return null;
    final cost = m['cost'];
    return AiModel(
      id: m['id'] as String,
      name: (m['name'] as String? ?? m['id'] as String).replaceAll(RegExp(r'\s+'), ' ').trim(),
      family: m['family'] as String? ?? '',
      released: DateTime.tryParse(m['release_date'] as String? ?? ''),
      priceIn: cost is Map ? (cost['input'] as num?)?.toDouble() : null,
      priceOut: cost is Map ? (cost['output'] as num?)?.toDouble() : null,
      retiring: m['status'] == 'deprecated',
    );
  }
}
