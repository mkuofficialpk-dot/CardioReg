// Decides how a page is read: is it printed or handwritten, and which route does it take. Pure: no network, no
// storage, so it is tested with a table of examples.
//
// The rules live in assets/reader/routes.json, not in code, so the reader lab can use the same file. Changing a
// rule is a change to that file. If it is missing or damaged, the copy built in here is used, so a bad file never stops reading.

import 'dart:convert';

import '../model/capture_page.dart';
import '../model/capture_section.dart';
import '../model/read_job.dart';
import '../model/writing.dart';

/// How to read one kind of page.
class ReadRoute {
  const ReadRoute({required this.name, required this.tier, this.escalateTo, this.verify = 'none', this.methods = const ['page']});

  final String name;
  final ReadTier tier;

  /// Where a doubtful answer gets its one second try. Null: no second try.
  final ReadTier? escalateTo;

  /// What a second reader checks: "none" or "critical".
  final String verify;

  /// Reading methods in the order to try them.
  final List<String> methods;
}

class RoutePolicy {
  RoutePolicy._(this._routes, this._byPageType, this._byWriting, this._minLetters, this._minLettersUsuallyHandwritten,
      this._usuallyHandwritten);

  static const assetPath = 'assets/reader/routes.json';

  /// Throws [FormatException] when a rule is missing or names something unknown.
  factory RoutePolicy.parse(String source) {
    try {
      final j = jsonDecode(source) as Map<String, Object?>;
      final routes = {
        for (final e in (j['routes'] as Map<String, Object?>).entries) e.key: _route(e.key, e.value as Map<String, Object?>),
      };
      ReadRoute named(Object? name) => routes[name] ?? (throw FormatException('Unknown route: $name'));
      final writing = j['by_writing'] as Map<String, Object?>;
      final printed = j['printed_when'] as Map<String, Object?>;
      return RoutePolicy._(
        routes,
        {for (final e in (j['by_page_type'] as Map<String, Object?>).entries) e.key: named(e.value)},
        {for (final w in Writing.values) w: named(writing[w.id])},
        printed['letters_at_least'] as int,
        printed['letters_at_least_if_usually_handwritten'] as int,
        {...(printed['usually_handwritten'] as List).cast<String>()},
      );
    } on TypeError catch (e) {
      throw FormatException('The reading rules are not in the expected form: $e');
    }
  }

  /// The rules shipped inside the code. A test keeps them the same as the file.
  static final RoutePolicy builtIn = RoutePolicy.parse(builtInSource);

  final Map<String, ReadRoute> _routes;
  final Map<String, ReadRoute> _byPageType;
  final Map<Writing, ReadRoute> _byWriting;
  final int _minLetters, _minLettersUsuallyHandwritten;
  final Set<String> _usuallyHandwritten;

  static ReadRoute _route(String name, Map<String, Object?> j) {
    ReadTier tier(Object? id) => ReadTier.fromId(id as String?) ?? (throw FormatException('Unknown tier: $id'));
    return ReadRoute(
      name: name,
      tier: tier(j['tier']),
      escalateTo: j['escalate_to'] == null ? null : tier(j['escalate_to']),
      verify: j['verify'] as String? ?? 'none',
      methods: (j['methods'] as List? ?? const ['page']).cast<String>(),
    );
  }

  ReadRoute? route(String? name) => _routes[name];

  ReadRoute? _fixedRoute(CaptureSection s) => s.pageTypes.length == 1 ? _byPageType[s.pageTypes.single] : null;

  /// True when every page of the section takes the same route, whatever its writing (ICU sheets). There is then
  /// nothing for the user to correct.
  bool isFixed(CaptureSection s) => _fixedRoute(s) != null;

  /// How the page is written: the user's choice, else what was measured. A page counts as printed only when enough
  /// printed text was recognised. Anything unsure counts as handwritten: that costs more, but never reads worse.
  Writing writingOf(CapturePage p, {int? letters}) {
    if (isFixed(p.section)) return Writing.handwritten;
    final chosen = p.writingChoice;
    if (chosen != null) return chosen;
    final n = letters ?? p.printedLetters;
    if (n == null) return Writing.handwritten;
    final needed = p.section.pageTypes.any(_usuallyHandwritten.contains) ? _minLettersUsuallyHandwritten : _minLetters;
    return n >= needed ? Writing.printed : Writing.handwritten;
  }

  /// [letters] is used when the page itself has not been measured yet.
  ReadRoute routeFor(CapturePage p, {int? letters}) =>
      _fixedRoute(p.section) ?? _byWriting[writingOf(p, letters: letters)]!;

  static const builtInSource = '''
{
  "version": 1,
  "routes": {
    "printed": {"tier": "fast", "escalate_to": "strong", "verify": "none", "methods": ["page"]},
    "handwritten": {"tier": "strong", "escalate_to": "strong_other", "verify": "none", "methods": ["page"]},
    "icu": {"tier": "strong", "escalate_to": "strong_other", "verify": "critical", "methods": ["icu_template", "page"]}
  },
  "by_page_type": {"icu_flow_sheet": "icu"},
  "by_writing": {"handwritten": "handwritten", "printed": "printed"},
  "printed_when": {
    "letters_at_least": 300,
    "letters_at_least_if_usually_handwritten": 600,
    "usually_handwritten": ["clinic_note", "op_note", "perfusion_record", "followup_note"]
  }
}
''';
}
