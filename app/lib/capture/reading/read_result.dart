// A section's reading, ready for the screens: the values (through the app's own import parser, so they are
// exactly what Import review will accept) and the evidence for each (why it is red, amber or green, and where on
// which photo it was found). Format: the reader lab's contract (docs/contract.md: cardioreg.json + evidence.json).

import 'dart:convert';

import '../../data/import_parser.dart';
import '../../fields.dart';

enum Evidence {
  /// Unsure, a check failed, pages disagree, or no source text: needs its own look.
  red,

  /// Read once and passed every check: waiting for the doctor.
  amber,

  /// A second reader agreed: still waiting for the doctor.
  green,
}

/// Where a value was found.
class SourceRef {
  const SourceRef({required this.page, this.asWritten, this.box});

  /// 1-based page number in the order the reader saw the pages.
  final int page;
  final String? asWritten;

  /// [ymin, xmin, ymax, xmax] in 0-1000 page units.
  final List<double>? box;
}

class ValueEvidence {
  const ValueEvidence({required this.status, this.reasons = const [], this.sources = const [], this.alternatives = const []});
  final Evidence status;
  final List<String> reasons;
  final List<SourceRef> sources;

  /// Other values seen for the same field, with their page ("1.4 on page 5").
  final List<(Object?, int?)> alternatives;

  static const none = ValueEvidence(status: Evidence.amber);
}

/// Something on a page the reader could not read.
class Unreadable {
  const Unreadable({required this.what, this.page, this.key, this.box});
  final String what;
  final int? page;

  /// The field it belongs to, when the reader knew ("Type it" then opens that field).
  final String? key;
  final List<double>? box;
}

/// Where an ICU row (hour, event, lab, shift) was read, and what about it needs its own look.
class IcuFlag {
  const IcuFlag(
      {required this.list, required this.row, required this.status, this.reasons = const [], this.cells = const {}, this.page, this.box});
  final String list; // readings | events | labs | fluids
  final Map<String, Object?> row;
  final Evidence status;
  final List<String> reasons;

  /// Which values the reasons are about: {"urine": ["reader not sure"]}; "*" is the whole row.
  final Map<String, List<String>> cells;
  final int? page;
  final List<double>? box;

  /// The same for a row of the reading and the same row of the record.
  String get id => idOf(list, row);

  static String idOf(String list, Map<String, Object?> row) => switch (list) {
        'fluids' => '$list|${row['date']}|${row['shift']}',
        'events' => '$list|${_time(row)}|${row['type']}|${row['product'] ?? ''}',
        _ => '$list|${_time(row)}',
      };
  static String _time(Map<String, Object?> row) => '${row['t']}'.replaceFirst('T', ' ');
}

class ReadResult {
  ReadResult._(this.raw, this.parsed, this._evidence);

  /// Builds from the stored reader output. Never throws: a damaged result reads as empty with a problem noted.
  factory ReadResult.from(Map<String, Object?>? raw) {
    raw ??= const {};
    final cardioreg = _map(raw['cardioreg']);
    final evidence = _map(raw['evidence']);
    ImportResult parsed;
    try {
      parsed = ImportParser.parse(jsonEncode(cardioreg));
    } on ImportError catch (e) {
      parsed = ImportResult({}, cardioreg.isEmpty ? [] : [e.message], {}, null);
    } catch (e) {
      parsed = ImportResult({}, ['The reading could not be opened.'], {}, null);
    }
    return ReadResult._(raw, parsed, evidence);
  }

  final Map<String, Object?> raw;

  /// Values exactly as Import review would take them.
  final ImportResult parsed;
  final Map<String, Object?> _evidence;

  static Map<String, Object?> _map(Object? v) => v is Map ? v.cast<String, Object?>() : const {};
  static List<Map<String, Object?>> _maps(Object? v) =>
      [for (final e in (v is List ? v : const [])) if (e is Map) e.cast<String, Object?>()];
  static List<double>? _box(Object? v) =>
      v is List && v.length == 4 && v.every((e) => e is num) ? [for (final e in v) (e as num).toDouble()] : null;
  static Evidence _status(Object? v) => switch (v) { 'red' => Evidence.red, 'green' => Evidence.green, _ => Evidence.amber };

  Map<String, Object?> get values => parsed.values;
  Map<String, Object?>? get icu => parsed.icu;

  /// Keys in the order the catalogue lists them (the order of the record), then any others.
  List<String> get keys {
    final order = {for (final (i, f) in Fields.sections.expand((s) => s.fields).indexed) f.k: i};
    return values.keys.toList()..sort((a, b) => (order[a] ?? 1 << 20).compareTo(order[b] ?? 1 << 20));
  }

  ValueEvidence evidenceFor(String key) {
    final e = _map(_map(_evidence['values'])[key]);
    if (e.isEmpty) {
      return parsed.uncertain.contains(key)
          ? const ValueEvidence(status: Evidence.red, reasons: ['the reader was unsure'])
          : ValueEvidence.none;
    }
    var status = _status(e['status']);
    if (parsed.uncertain.contains(key)) status = Evidence.red;
    return ValueEvidence(
      status: status,
      reasons: [for (final r in (e['reasons'] as List? ?? const [])) r.toString()],
      sources: [
        for (final s in _maps(e['sources']))
          if (s['page'] is num)
            SourceRef(page: (s['page'] as num).toInt(), asWritten: s['as_written']?.toString(), box: _box(s['box'])),
      ],
      alternatives: [
        for (final a in _maps(e['alternatives'])) (a['value'], (a['page'] as num?)?.toInt()),
      ],
    );
  }

  List<Unreadable> get unreadable => [
        for (final u in _maps(_evidence['unreadable']))
          Unreadable(
            what: (u['what'] ?? 'Part of the page').toString(),
            page: (u['page'] as num?)?.toInt(),
            key: Fields.byKey.containsKey(u['key']) ? u['key'] as String : null,
            box: _box(u['box']),
          ),
      ];

  /// Every ICU row the reader placed on a photo.
  List<IcuFlag> get icuRows => [
        for (final r in _maps(_evidence['icu_rows']))
          IcuFlag(
            list: (r['list'] ?? 'readings').toString(),
            row: _map(r['row']),
            status: _status(r['status']),
            reasons: _words(r['reasons']),
            cells: _cells(r),
            page: (r['page'] as num?)?.toInt(),
            box: _box(r['box']),
          ),
      ];

  List<IcuFlag> get icuFlags => [for (final r in icuRows) if (r.status == Evidence.red) r];

  static List<String> _words(Object? v) => [for (final x in (v is List ? v : const [])) x.toString()];

  static Map<String, List<String>> _cells(Map<String, Object?> r) {
    final given = _map(r['flags']);
    if (given.isNotEmpty) return {for (final e in given.entries) e.key: _words(e.value)};
    // Without them: a row with one value is about that value.
    final keys = _map(r['row']).keys.where((k) => !const {'t', 'date', 'shift', 'ok', 'type', 'product', 'units', 'note'}.contains(k)).toList();
    return {keys.length == 1 ? keys.single : '*': _words(r['reasons'])};
  }

  /// Plain-words notes for the doctor ("Names and numbers on photo 1 were covered before reading.").
  List<String> get warnings => [for (final w in (_evidence['warnings'] as List? ?? const [])) w.toString()];

  /// Values left out with the reason (from the app's own parser and the reader).
  List<String> get problems => [
        ...parsed.problems,
        for (final p in (_evidence['problems'] as List? ?? const [])) p.toString(),
      ];

  bool get isEmpty => values.isEmpty && icu == null;
}
