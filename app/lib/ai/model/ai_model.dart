// One model of an AI, as far as it is known. Null means "not known", never a guess.

class AiModel {
  const AiModel({
    required this.id,
    required this.name,
    this.family = '',
    this.released,
    this.priceIn,
    this.priceOut,
    this.photos,
    this.free,
    this.retiring = false,
  });

  final String id, name, family;
  final DateTime? released;

  /// US dollars per million tokens.
  final double? priceIn, priceOut;

  /// Can it read photos? Can it be used without paying?
  final bool? photos, free;

  /// The company has said it will be switched off.
  final bool retiring;

  AiModel withFree(bool? free) => AiModel(
      id: id, name: name, family: family, released: released, priceIn: priceIn, priceOut: priceOut, photos: photos, free: free, retiring: retiring);

  static AiModel fromJson(Map<String, Object?> j) => AiModel(
        id: j['id'] as String,
        name: j['n'] as String? ?? j['id'] as String,
        family: j['f'] as String? ?? '',
        released: DateTime.tryParse(j['r'] as String? ?? ''),
        priceIn: (j['i'] as num?)?.toDouble(),
        priceOut: (j['o'] as num?)?.toDouble(),
        photos: j['p'] as bool?,
        free: j['z'] as bool?,
        retiring: j['x'] == true,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'n': name,
        if (family.isNotEmpty) 'f': family,
        if (released != null) 'r': released!.toIso8601String(),
        if (priceIn != null) 'i': priceIn,
        if (priceOut != null) 'o': priceOut,
        if (photos != null) 'p': photos,
        if (free != null) 'z': free,
        if (retiring) 'x': true,
      };
}

/// Which of an AI's models may be shown and used.
enum ModelPlan {
  free('Free'),
  paid('Paid'),
  both('Both');

  const ModelPlan(this.label);
  final String label;

  /// A model that is not known to be free or paid is shown under each, so a new one is never hidden. An old one that is
  /// being switched off is only shown under Both.
  bool allows(AiModel m) => switch (this) {
        both => true,
        _ when m.free == null => !m.retiring,
        free => m.free!,
        paid => !m.free!,
      };
}

/// The two kinds of page an AI chooses a model for.
enum PageKind { handwritten, printed }
