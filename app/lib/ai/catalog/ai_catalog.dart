// Everything known about AIs before a key is entered: the built-in ones, and the directory for the rest.

import 'dart:convert';

import '../model/ai_model.dart';
import '../model/ai_provider.dart';
import 'ai_directory.dart';

class AiCatalog {
  AiCatalog._(this.builtIn, this._names, this.directory);

  static const providersAsset = 'assets/ai/providers.json', directoryAsset = 'assets/ai/directory.json';

  factory AiCatalog.parse(String providers, AiDirectory directory) {
    final j = jsonDecode(providers) as Map<String, Object?>;
    return AiCatalog._(
      [for (final p in j['providers'] as List) AiProvider.fromJson((p as Map).cast())],
      (j['directory_names'] as Map<String, Object?>).map((k, v) => MapEntry(k, v as Map<String, Object?>)),
      directory,
    );
  }

  final List<AiProvider> builtIn;
  final Map<String, Map<String, Object?>> _names;
  AiDirectory directory;

  AiProvider? builtInById(String id) => builtIn.where((p) => p.id == id).firstOrNull;

  /// Directory ids that belong to a built-in AI.
  Set<String> get knownDirectoryIds => {for (final p in builtIn) p.directoryId};

  List<AiProvider> searchBuiltIn(String query) => [for (final p in builtIn) if (p.matches(query)) p];

  /// Companies in the directory, best known first. Built-in ones are left out: they are shown on their own.
  List<AiProvider> searchDirectory(String query, {int limit = 20}) {
    final known = knownDirectoryIds;
    final found = [
      for (final e in directory.entries.values)
        if (!known.contains(e.id) && e.base.isNotEmpty) _fromDirectory(e),
    ].where((p) => p.matches(query)).toList();
    final q = query.trim().toLowerCase();
    int rank(AiProvider p) => _names.containsKey(p.directoryId)
        ? 0
        : p.name.toLowerCase().startsWith(q)
            ? 1
            : 2;
    found.sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return found.take(limit).toList();
  }

  AiProvider _fromDirectory(DirectoryEntry e) {
    final more = _names[e.id] ?? const {};
    return AiProvider(
      id: 'dir_${e.id}',
      name: more['name'] as String? ?? e.name,
      company: more['company'] as String? ?? Uri.parse(e.base).host,
      also: [e.name, ...?(more['also'] as List?)?.cast<String>()],
      base: e.base,
      wire: e.wire,
      origin: AiOrigin.directory,
      directoryId: e.id,
      logo: more.isEmpty ? '' : more['logo'] as String? ?? e.id,
      freeRule: FreeRule.price,
    );
  }

  /// True when the list holds a model the directory has never heard of, so a newer directory is worth getting.
  bool isMissing(AiProvider p, List<AiModel> listed) {
    final e = directory.entries[p.directoryId];
    return e != null && listed.any((m) => !e.photoModels.containsKey(m.id) && !e.textOnly.contains(m.id) && !_otherWork.hasMatch(m.id));
  }

  /// Joins the AI's own list (which models exist for this key) with what the directory knows about them.
  /// Models that can't read photos are left out; the newest come first and retiring ones last.
  List<AiModel> describe(AiProvider p, List<AiModel> listed, {Set<String> provenFree = const {}}) {
    final e = directory.entries[p.directoryId];
    final out = <AiModel>[];
    for (final m in listed) {
      final known = e?.photoModels[m.id];
      final photos = known != null ? true : m.photos ?? ((e?.textOnly.contains(m.id) ?? false) || _otherWork.hasMatch(m.id) ? false : null);
      if (photos == false) continue;
      final full = AiModel(
        id: m.id,
        name: (known?.name ?? m.name).replaceFirst(RegExp(r'\s*\(free\)$'), ''),
        family: known?.family ?? '',
        released: known?.released ?? m.released,
        priceIn: m.priceIn ?? known?.priceIn,
        priceOut: m.priceOut ?? known?.priceOut,
        photos: photos,
        retiring: known?.retiring ?? m.retiring,
      );
      out.add(full.withFree(provenFree.contains(m.id) ? true : _isFree(p, full)));
    }
    final long = DateTime(1970);
    return out
      ..sort((a, b) {
        if (a.retiring != b.retiring) return a.retiring ? 1 : -1;
        final byDate = (b.released ?? long).compareTo(a.released ?? long);
        return byDate != 0 ? byDate : a.name.compareTo(b.name);
      });
  }

  static bool? _isFree(AiProvider p, AiModel m) {
    final byPrice = m.priceIn == null || m.priceOut == null ? null : m.priceIn == 0 && m.priceOut == 0;
    return switch (p.freeRule) {
      FreeRule.all => true,
      FreeRule.none => false,
      FreeRule.price => byPrice,
      FreeRule.listed => p.freeIds.contains(m.id) || byPrice == true
          ? true
          : p.paidIds.contains(m.id)
              ? false
              : null,
      FreeRule.unknown => null,
    };
  }

  /// Names of models made for other work (speech, drawing, search).
  static final _otherWork = RegExp(
      r'embed|tts|audio|speech|voice|whisper|transcri|translate|live|realtime|image|imagen|banana|veo|video|lyria|guard|moderation|rerank|deep-research|computer-use|robotics',
      caseSensitive: false);
}
