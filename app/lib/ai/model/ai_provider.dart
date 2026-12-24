// A company (or address) that can read pages with a key. Pure data: the built-in ones come from
// assets/ai/providers.json, others from the public directory or typed in by the user.

/// The three ways AI companies are talked to. Almost every other company copies the first.
enum AiWire {
  openai('openai', 'OpenAI'),
  anthropic('anthropic', 'Claude'),
  gemini('gemini', 'Gemini');

  const AiWire(this.id, this.label);
  final String id, label;
  static AiWire fromId(Object? id) => values.firstWhere((w) => w.id == id, orElse: () => openai);
}

/// How a provider's models are known to be free or paid.
enum FreeRule {
  /// Every model is free up to a limit.
  all,
  none,

  /// Free when its price is zero.
  price,

  /// Named one by one in the providers file. A new model is "not known" until it has been tried.
  listed,

  /// The user added this AI by its address: nothing is known.
  unknown;

  static FreeRule fromId(Object? id) => values.firstWhere((r) => r.name == id, orElse: () => unknown);
}

enum AiOrigin { builtIn, directory, own }

class AiProvider {
  const AiProvider({
    required this.id,
    required this.name,
    required this.base,
    required this.wire,
    required this.origin,
    this.company = '',
    this.keyPage = '',
    this.keyPlace = '',
    this.keyCheck = '',
    this.directoryId = '',
    this.logo = '',
    this.listedAsFree = false,
    this.recommended = false,
    this.mayKeepFree = false,
    this.freeRule = FreeRule.unknown,
    this.freeIds = const {},
    this.paidIds = const {},
    this.also = const [],
    this.ask = const {},
  });

  final String id, name, company;

  /// The one address the key and pages go to. Always https, without a slash at the end.
  final String base;
  final AiWire wire;
  final AiOrigin origin;

  /// Where a key is made: the page, and what that place is called.
  final String keyPage, keyPlace;

  /// A path that checks the key, for companies that show their model list to anyone.
  final String keyCheck;
  final String directoryId, logo;
  final bool listedAsFree, recommended, mayKeepFree;
  final FreeRule freeRule;
  final Set<String> freeIds, paidIds;

  /// Other words people search for.
  final List<String> also;

  /// Extra settings of this AI's own for reading a page, such as answering without "thinking" first.
  final Map<String, Object?> ask;

  String get host => Uri.parse(base).host;
  String get place => keyPlace.isEmpty ? 'its website' : keyPlace;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return '$name $company ${also.join(' ')}'.toLowerCase().contains(q);
  }

  static AiProvider fromJson(Map<String, Object?> j) => AiProvider(
        id: j['id'] as String,
        name: j['name'] as String,
        base: j['base'] as String,
        wire: AiWire.fromId(j['wire']),
        origin: AiOrigin.values.firstWhere((o) => o.name == j['origin'], orElse: () => AiOrigin.builtIn),
        company: j['company'] as String? ?? '',
        keyPage: j['key_page'] as String? ?? '',
        keyPlace: j['key_place'] as String? ?? '',
        keyCheck: j['key_check'] as String? ?? '',
        directoryId: j['directory'] as String? ?? '',
        logo: j['logo'] as String? ?? '',
        listedAsFree: j['list'] == 'free',
        recommended: j['recommended'] == true,
        mayKeepFree: j['may_keep_free'] == true,
        freeRule: FreeRule.fromId(j['free']),
        freeIds: {...?(j['free_ids'] as List?)?.cast<String>()},
        paidIds: {...?(j['paid_ids'] as List?)?.cast<String>()},
        also: [...?(j['also'] as List?)?.cast<String>()],
        ask: {...?(j['ask'] as Map?)?.cast<String, Object?>()},
      );

  /// Only what an AI that is not built in needs to be used again. Built-in ones are read from the file each time.
  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'base': base,
        'wire': wire.id,
        'origin': origin.name,
        'company': company,
        'key_page': keyPage,
        'key_place': keyPlace,
        'directory': directoryId,
        'logo': logo,
        'free': freeRule.name,
      };
}

/// Checks an address typed by the user. Returns the tidy address, or why it can't be used.
({String? base, String? problem}) checkAddress(String typed) {
  final text = typed.trim().replaceFirst(RegExp(r'/+$'), '');
  final uri = Uri.tryParse(text);
  if (uri != null && uri.scheme == 'http') {
    return (base: null, problem: 'This address isn’t secure. Use one that starts with https://.');
  }
  final good = uri != null &&
      uri.scheme == 'https' &&
      uri.host.contains('.') &&
      !text.contains(RegExp(r'\s')) &&
      uri.userInfo.isEmpty &&
      !uri.hasQuery &&
      !uri.hasFragment;
  return good
      ? (base: text, problem: null)
      : (base: null, problem: 'This isn’t a full address. Copy it again, starting with https://.');
}
