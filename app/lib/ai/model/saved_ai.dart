// An AI the user added: everything except its key, which is only ever in the secure key store.

import 'ai_model.dart';
import 'ai_provider.dart';

enum AiStatus {
  working('Working'),
  limit('Limit used today'),
  noCredit('No credit left'),
  badKey('Key not accepted'),
  untested('Not tested yet');

  const AiStatus(this.label);
  final String label;

  /// Pages can still be sent to it now or later.
  bool get usable => this != badKey && this != noCredit;
}

class SavedAi {
  const SavedAi({
    required this.provider,
    required this.keyEnd,
    required this.addedAt,
    this.status = AiStatus.untested,
    this.plan = ModelPlan.free,
    this.picks = const {},
    this.models = const [],
    this.modelsAt,
    this.newSince = const {},
    this.untried = const {},
    this.unusable = const {},
    this.provenFree = const {},
  });

  final AiProvider provider;

  /// The last four characters of the key, to tell keys apart.
  final String keyEnd;
  final DateTime addedAt;
  final AiStatus status;
  final ModelPlan plan;

  /// Models the user chose themselves. A kind of page without one is on Automatic.
  final Map<PageKind, String> picks;
  final List<AiModel> models;
  final DateTime? modelsAt;

  /// Models that appeared after the AI was added, and when.
  final Map<String, DateTime> newSince;

  /// New models that have not read the sample page yet: Automatic leaves them alone.
  final Set<String> untried;

  /// Models this key can't use, or that failed the sample page.
  final Set<String> unusable;

  /// Models of unknown price that answered on a free key.
  final Set<String> provenFree;

  String get id => provider.id;
  String get name => provider.name;

  SavedAi copyWith({
    String? keyEnd,
    AiStatus? status,
    ModelPlan? plan,
    Map<PageKind, String>? picks,
    List<AiModel>? models,
    DateTime? modelsAt,
    Map<String, DateTime>? newSince,
    Set<String>? untried,
    Set<String>? unusable,
    Set<String>? provenFree,
  }) =>
      SavedAi(
        provider: provider,
        keyEnd: keyEnd ?? this.keyEnd,
        addedAt: addedAt,
        status: status ?? this.status,
        plan: plan ?? this.plan,
        picks: picks ?? this.picks,
        models: models ?? this.models,
        modelsAt: modelsAt ?? this.modelsAt,
        newSince: newSince ?? this.newSince,
        untried: untried ?? this.untried,
        unusable: unusable ?? this.unusable,
        provenFree: provenFree ?? this.provenFree,
      );

  static SavedAi fromJson(Map<String, Object?> j, AiProvider? Function(String id) builtIn) {
    Set<String> ids(String k) => {...?(j[k] as List?)?.cast<String>()};
    final p = (j['provider'] as Map).cast<String, Object?>();
    return SavedAi(
      provider: builtIn(p['id'] as String) ?? AiProvider.fromJson(p),
      keyEnd: j['key_end'] as String,
      addedAt: DateTime.parse(j['added_at'] as String),
      status: AiStatus.values.firstWhere((s) => s.name == j['status'], orElse: () => AiStatus.untested),
      plan: ModelPlan.values.firstWhere((s) => s.name == j['plan'], orElse: () => ModelPlan.free),
      picks: {
        for (final e in ((j['picks'] as Map?) ?? const {}).entries)
          if (PageKind.values.asNameMap()[e.key] case final kind?) kind: e.value as String,
      },
      models: [for (final m in (j['models'] as List?) ?? const []) AiModel.fromJson((m as Map).cast())],
      modelsAt: DateTime.tryParse(j['models_at'] as String? ?? ''),
      newSince: {
        for (final e in ((j['new_since'] as Map?) ?? const {}).entries) e.key as String: DateTime.parse(e.value as String),
      },
      untried: ids('untried'),
      unusable: ids('unusable'),
      provenFree: ids('proven_free'),
    );
  }

  Map<String, Object?> toJson() => {
        'provider': provider.toJson(),
        'key_end': keyEnd,
        'added_at': addedAt.toIso8601String(),
        'status': status.name,
        'plan': plan.name,
        'picks': {for (final e in picks.entries) e.key.name: e.value},
        'models': [for (final m in models) m.toJson()],
        if (modelsAt != null) 'models_at': modelsAt!.toIso8601String(),
        'new_since': {for (final e in newSince.entries) e.key: e.value.toIso8601String()},
        'untried': [...untried],
        'unusable': [...unusable],
        'proven_free': [...provenFree],
      };
}
