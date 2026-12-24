// Puts the answers of a section's pages together into one result. On the tablet, no network.

import '../../data/import_parser.dart';
import '../../fields.dart';
import '../model/capture_section.dart';
import '../model/case_facts.dart';
import '../model/read_job.dart';
import 'result_merge.dart';

abstract interface class SectionAssembler {
  /// [pages] in page order; null for a page that could not be read. In the result, page 1 is the first of them.
  Map<String, Object?> assemble(CaptureSection section, List<PageAnswer?> pages, CaseDates dates);
}

/// Adds page after page: the first value read stays, a page that disagrees turns it red with both readings shown.
class MergeAssembler implements SectionAssembler {
  const MergeAssembler();

  @override
  Map<String, Object?> assemble(CaptureSection section, List<PageAnswer?> pages, CaseDates dates) {
    var out = const <String, Object?>{};
    for (final (i, page) in pages.indexed) {
      out = ResultMerge.addPages(out, page?.result ?? _unread, i);
    }
    return out;
  }

  /// Never silent: the doctor sees that the page's values are missing.
  static const _unread = <String, Object?>{
    'evidence': {
      'unreadable': [
        {'what': 'The whole page', 'page': 1},
      ],
    },
  };
}

/// The same, except for lab reports: several dated reports are not expected to agree. A value from before surgery is the
/// latest result before it, the peak creatinine is the highest one after it, and a result from after surgery is never
/// taken for one from before. (The lab's rule: reader/labs.py.)
class DatedAssembler implements SectionAssembler {
  const DatedAssembler();

  static const _before = {'hb', 'creatinine', 'tlc', 'platelets', 'hba1c', 'albumin', 'bilirubin', 'inr_preop', 'ntprobnp', 'tsh'};
  static const _peaks = {'peak_creatinine': 'creatinine'};

  @override
  Map<String, Object?> assemble(CaptureSection section, List<PageAnswer?> pages, CaseDates dates) {
    const merge = MergeAssembler();
    if (section != CaptureSection.labs || dates.isEmpty) return merge.assemble(section, pages, dates);
    final results = {
      for (final k in _before) k: [for (final (i, p) in pages.indexed) if (p != null) if (_Result.of(p.result, k, i + 1) case final r?) r],
    }..removeWhere((_, found) => !found.any((r) => r.day != null));
    if (results.isEmpty) return merge.assemble(section, pages, dates);

    final rest = [for (final p in pages) p == null ? null : PageAnswer(_without(p.result, results.keys.toSet()), doubts: p.doubts)];
    final out = merge.assemble(section, rest, dates);
    final values = {..._map(out['cardioreg'])}, evidence = {..._map(out['evidence'])};
    final why = {..._map(evidence['values'])};
    final uncertain = {...(values['_uncertain'] as List? ?? const []).map((e) => '$e')};
    final problems = [...(evidence['problems'] as List? ?? const [])];
    void put(String key, _Pick p) {
      values[key] = p.value;
      why[key] = p.evidence;
      if (p.evidence['status'] == 'red') uncertain.add(key);
    }

    results.forEach((key, found) {
      final pick = _latestBefore(found, dates);
      if (pick != null) {
        put(key, pick);
      } else {
        problems.add('${Fields.byKey[key]?.label ?? key}: no result from before ${dates.surgery.isNotEmpty ? 'surgery' : 'admission'} was found, '
            'only later ones (${{for (final r in found) r.day}.join(', ')}). Left empty.');
      }
    });
    for (final MapEntry(key: peak, value: of) in _peaks.entries) {
      final after = [for (final r in results[of] ?? const <_Result>[]) if (r.day != null && r.isAfter(dates) && r.value is num) r];
      if (after.isEmpty || values.containsKey(peak)) continue;
      put(peak, _Pick.from(after.reduce((a, b) => (b.value as num) > (a.value as num) ? b : a)));
    }
    values['_uncertain'] = [...uncertain];
    return {
      'cardioreg': values,
      'evidence': {...evidence, 'values': why, 'problems': problems},
    };
  }

  /// Null when every result is from later.
  static _Pick? _latestBefore(List<_Result> found, CaseDates dates) {
    final before = [for (final r in found) if (r.day != null && r.isBefore(dates)) r]..sort((a, b) => a.day!.compareTo(b.day!));
    final undated = [for (final r in found) if (r.day == null) r];
    if (before.isEmpty && undated.isEmpty) return null;
    final best = before.isEmpty ? undated.first : before.last;
    // Another day may differ. A different result without a date can't be placed, so the doctor has to look.
    final doubt = [for (final r in undated) if (r != best && '${r.value}' != '${best.value}') r];
    return _Pick.from(best, others: [for (final r in found) if (r != best && '${r.value}' != '${best.value}') r], reasons: [
      for (final r in doubt) 'pages differ: photo ${r.page} has no date and says ${r.value}',
      if (before.isEmpty) 'the report has no date: it may be from after surgery',
    ]);
  }

  static Map<String, Object?> _map(Object? v) => v is Map ? v.cast<String, Object?>() : const {};

  static Map<String, Object?> _without(Map<String, Object?> result, Set<String> keys) {
    final values = {..._map(result['cardioreg'])}..removeWhere((k, _) => keys.contains(k));
    values['_uncertain'] = [for (final k in values['_uncertain'] as List? ?? const []) if (!keys.contains('$k')) k];
    final evidence = {..._map(result['evidence'])};
    evidence['values'] = {..._map(evidence['values'])}..removeWhere((k, _) => keys.contains(k));
    return {...result, 'cardioreg': values, 'evidence': evidence};
  }
}

/// One page's result for one test.
class _Result {
  const _Result(this.value, this.page, this.day, this.evidence);
  final Object? value;
  final int page;

  /// yyyy-mm-dd, or null when the report shows no date.
  final String? day;
  final Map<String, Object?> evidence;

  static _Result? of(Map<String, Object?> result, String key, int page) {
    final value = DatedAssembler._map(result['cardioreg'])[key];
    if (value == null) return null;
    final evidence = DatedAssembler._map(DatedAssembler._map(DatedAssembler._map(result['evidence'])['values'])[key]);
    final sources = [
      for (final s in evidence['sources'] as List? ?? const []) {...DatedAssembler._map(s), 'page': page},
    ];
    final day = sources.map((s) => s['date']).whereType<String>().firstOrNull;
    return _Result(value, page, day == null ? null : ImportParser.date(day), {...evidence, 'sources': sources});
  }

  bool isBefore(CaseDates d) => d.surgery.isNotEmpty ? day!.compareTo(d.surgery) < 0 : day!.compareTo(d.admission) <= 0;
  bool isAfter(CaseDates d) => day!.compareTo(d.surgery.isNotEmpty ? d.surgery : d.admission) > 0;
}

class _Pick {
  const _Pick(this.value, this.evidence);
  final Object? value;
  final Map<String, Object?> evidence;

  factory _Pick.from(_Result r, {List<_Result> others = const [], List<String> reasons = const []}) => _Pick(r.value, {
        ...r.evidence,
        'status': reasons.isEmpty ? r.evidence['status'] ?? 'amber' : 'red',
        'reasons': [...(r.evidence['reasons'] as List? ?? const []), ...reasons],
        'alternatives': [for (final o in others) {'value': o.value, 'page': o.page}],
      });
}
