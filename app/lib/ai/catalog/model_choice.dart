// What "Automatic" means. Pure rules, tested with the real model lists.
//
// Within one AI: only the newest model of each family counts, and only if it came out at most six months before the
// newest of them all. The dearest of those is taken as the strongest (companies price by strength), and free ones
// always go before paid ones.
//  - Handwritten pages get the strongest.
//  - Printed pages get the next free one, so the strongest one's daily limit is kept for handwriting. When it has to
//    be a paid one, they get one that costs at most a third.
//
// Between AIs: one with a free model goes first; a paid one is used only when there is no free one.

import '../model/ai_model.dart';
import '../model/saved_ai.dart';

class ModelChoice {
  const ModelChoice._();

  /// Names that mark a special version, or a moving name for a model that is also listed itself.
  static final _special = RegExp(r'latest|preview|healthcare|multi-agent|codex|reasoning|router|customtools|/free$', caseSensitive: false);
  static const _current = Duration(days: 184);

  /// Models Automatic may use for this AI, strongest first.
  static List<AiModel> ranked(SavedAi ai) {
    final open = [
      for (final m in ai.models)
        if (!m.retiring && ai.plan.allows(m) && !ai.untried.contains(m.id) && !ai.unusable.contains(m.id)) m,
    ];
    final plain = [for (final m in open) if (!_special.hasMatch('${m.id} ${m.name}')) m];
    final base = plain.isEmpty ? open : plain;
    final free = [for (final m in base) if (m.free == true) m];
    return _strongestFirst(free.isEmpty ? base : free);
  }

  /// A new model that would come first if it were allowed. A model of unknown price is worth a try on a free key: the
  /// key can't be charged, and the answer shows whether it is free.
  static AiModel? preferredUntried(SavedAi ai) {
    if (ai.untried.isEmpty) return null;
    final hopeful = ai.copyWith(untried: {}, models: [
      for (final m in ai.models) m.free == null && ai.untried.contains(m.id) ? m.withFree(true) : m,
    ]);
    final first = ranked(hopeful).firstOrNull;
    return first != null && ai.untried.contains(first.id) ? ai.models.firstWhere((m) => m.id == first.id) : null;
  }

  static List<AiModel> _strongestFirst(List<AiModel> from) {
    final dates = [for (final m in from) if (m.released != null) m.released!]..sort();
    final newest = dates.lastOrNull;
    final byDate = [...from]..sort((a, b) => _date(b).compareTo(_date(a)));
    final families = <String>{};
    final now = [
      for (final m in byDate)
        if (newest == null || (m.released != null && newest.difference(m.released!) < _current))
          if (families.add(m.family.isEmpty ? m.id : m.family)) m,
    ];
    return now
      ..sort((a, b) {
        final byPrice = (b.priceOut ?? 0).compareTo(a.priceOut ?? 0);
        return byPrice != 0 ? byPrice : _date(b).compareTo(_date(a));
      });
  }

  static DateTime _date(AiModel m) => m.released ?? DateTime(1970);

  static AiModel? automatic(SavedAi ai, PageKind kind) {
    final r = ranked(ai);
    if (r.isEmpty) return null;
    final top = r.first;
    if (kind == PageKind.handwritten || r.length == 1) return top;
    if (top.free != false) return r[1];
    final price = top.priceOut ?? 0;
    return r.where((m) => (m.priceOut ?? 0) <= price / 3).firstOrNull ?? r.where((m) => (m.priceOut ?? 0) < price).firstOrNull ?? top;
  }

  /// The model in use: the user's own choice while it still exists, else the automatic one.
  static AiModel? inUse(SavedAi ai, PageKind kind) =>
      ai.models.where((m) => m.id == ai.picks[kind]).firstOrNull ?? automatic(ai, kind);
}

/// Which AI reads what, over all the AIs the user added.
class ReadingPlan {
  const ReadingPlan({this.handwritten, this.printed, this.second});
  final SavedAi? handwritten, printed;

  /// Reads an unclear page once more: always a different AI than the one for handwriting.
  final SavedAi? second;

  /// [chosen]: the AI the user picked for a kind of page, by id. Without one it is automatic.
  factory ReadingPlan.of(List<SavedAi> ais, Map<PageKind, String> chosen) {
    final usable = [for (final a in ais) if (a.status.usable && ModelChoice.inUse(a, PageKind.handwritten) != null) a];
    bool isFree(SavedAi a, PageKind k) => ModelChoice.inUse(a, k)?.free != false;
    final order = [
      ...usable.where((a) => isFree(a, PageKind.handwritten)),
      ...usable.where((a) => !isFree(a, PageKind.handwritten)),
    ];
    SavedAi? pick(PageKind k) => usable.where((a) => a.id == chosen[k]).firstOrNull;
    final hand = pick(PageKind.handwritten) ?? order.firstOrNull;
    final next = order.length > 1 && isFree(order[1], PageKind.printed) ? order[1] : order.firstOrNull;
    return ReadingPlan(
      handwritten: hand,
      printed: pick(PageKind.printed) ?? next,
      second: order.where((a) => a.id != hand?.id).firstOrNull,
    );
  }
}
