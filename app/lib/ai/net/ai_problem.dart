// Everything that can go wrong with an AI, in the few kinds the screens can explain. The AI's own error text is
// never shown or logged: it can repeat parts of the request.

enum AiProblem {
  offline,
  badKey,

  /// Something answered, but not like an AI: wrong address or connection type.
  notAnAi,

  /// The model can't read photos, or read the sample page badly.
  cannotRead,

  /// This key can't use that model.
  modelUnavailable,

  /// The free limit is used up for now.
  limit,
  noCredit,

  /// The AI is overloaded or did not answer in time.
  busy,
  other,
}

class AiException implements Exception {
  const AiException(this.problem, {this.retryAfter});
  final AiProblem problem;
  final Duration? retryAfter;

  @override
  String toString() => 'AiException(${problem.name})';
}

/// Works out the problem from an answer that is not 200. [aboutModel]: the request named a model.
AiException problemFrom(int status, String body, {required bool aboutModel, String? retryAfter}) {
  bool says(String words) => RegExp(words, caseSensitive: false).hasMatch(body);
  final wait = int.tryParse(retryAfter ?? '');
  final problem = switch (status) {
    401 => AiProblem.badKey,
    400 when says(r'api[ _]key[ _](not valid|invalid)|invalid[ _]api[ _]key|incorrect api key') => AiProblem.badKey,
    402 => AiProblem.noCredit,
    400 || 403 || 429 when says(r'credit balance|insufficient_quota|insufficient credit|no credit') => AiProblem.noCredit,
    403 => aboutModel ? AiProblem.modelUnavailable : AiProblem.badKey,
    404 => aboutModel ? AiProblem.modelUnavailable : AiProblem.notAnAi,
    // Google answers this way for a model that a free key may never use.
    429 when says(r'limit: 0\b') => AiProblem.modelUnavailable,
    429 => AiProblem.limit,
    400 || 415 || 422 when aboutModel && says(r'image|vision|multimodal|modalit') => AiProblem.cannotRead,
    408 => AiProblem.busy,
    >= 500 => AiProblem.busy,
    >= 300 && < 400 || 405 => AiProblem.notAnAi,
    _ => AiProblem.other,
  };
  return AiException(problem, retryAfter: wait == null ? null : Duration(seconds: wait));
}
