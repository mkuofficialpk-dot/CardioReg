// Talks to one AI. The rules that protect the key are here, in one place:
//  - it is sent only to the provider's own https address, in a header, never in the address itself;
//  - redirects are not followed, so an answer can't send the key somewhere else;
//  - neither the key nor what the AI answers to a failed request is logged or put in an error.
//
// Every call throws [AiException] and nothing else.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../model/ai_model.dart';
import '../model/ai_provider.dart';
import 'ai_problem.dart';
import 'ai_wire_format.dart';

class AiClient {
  AiClient({http.Client Function()? connect, this.listTimeout = const Duration(seconds: 20), this.readTimeout = const Duration(seconds: 90), this.pageTimeout = const Duration(minutes: 3)})
      : _connect = connect ?? http.Client.new;

  final http.Client Function() _connect;
  final Duration listTimeout, readTimeout;

  /// A full ICU sheet takes a strong model a while.
  final Duration pageTimeout;

  /// Models that refused to be held to a form. They are asked in words only.
  final Set<String> _wordsOnly = {};

  /// The models this key can use, as the AI itself lists them. Also proves that the key is right.
  Future<List<AiModel>> listModels(AiProvider p, String key) async {
    final format = WireFormat.of(p.wire);
    if (p.keyCheck.isNotEmpty) await _send(p, 'GET', p.keyCheck, key, timeout: listTimeout);
    final models = <AiModel>[];
    String? next = format.listPath;
    for (var page = 0; next != null && page < 10; page++) {
      final body = await _send(p, 'GET', next, key, timeout: listTimeout);
      final (found, more) = _understood(() => format.models(body));
      models.addAll(found);
      next = more;
    }
    return models;
  }

  /// Sends one page and a question about it, and returns the AI's answer as text.
  /// [schema]: the form the answer must have.
  Future<String> ask(AiProvider p, String key, String model, Uint8List jpeg, String question, {Map<String, Object?>? schema}) async {
    final format = WireFormat.of(p.wire), picture = base64Encode(jpeg), name = '${p.base} $model';
    Future<Map<String, Object?>> send({required bool strict}) => _send(p, 'POST', format.askPath(model), key,
        aboutModel: true,
        timeout: schema == null ? readTimeout : pageTimeout,
        body: strict ? format.question(model, picture, question, schema: schema, extra: p.ask) : format.question(model, picture, question));

    Map<String, Object?> body;
    try {
      body = await send(strict: schema != null && !_wordsOnly.contains(name));
    } on AiException catch (e) {
      // "I don't know this setting": every company has its own, and not every model takes them.
      if (schema == null || _wordsOnly.contains(name) || e.problem != AiProblem.other) rethrow;
      body = await send(strict: false);
      _wordsOnly.add(name);
    }
    final text = _understood(() => format.answer(body));
    if (text.trim().isEmpty) throw const AiException(AiProblem.cannotRead);
    return text;
  }

  T _understood<T>(T Function() read) {
    try {
      return read();
    } on TypeError {
      throw const AiException(AiProblem.notAnAi);
    } on FormatException {
      throw const AiException(AiProblem.notAnAi);
    }
  }

  Future<Map<String, Object?>> _send(AiProvider p, String method, String path, String key,
      {bool aboutModel = false, required Duration timeout, Map<String, Object?>? body}) async {
    if (checkAddress(p.base).base == null) throw const AiException(AiProblem.notAnAi);
    final client = _connect();
    try {
      final request = http.Request(method, Uri.parse('${p.base}$path'))
        ..followRedirects = false
        ..headers.addAll(WireFormat.of(p.wire).headers(key));
      if (body != null) {
        request.headers['content-type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      final response = await client.send(request).then(http.Response.fromStream).timeout(timeout);
      final text = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (response.statusCode != 200) {
        throw problemFrom(response.statusCode, text, aboutModel: aboutModel, retryAfter: response.headers['retry-after']);
      }
      return jsonDecode(text) as Map<String, Object?>;
    } on AiException {
      rethrow;
    } on TimeoutException {
      throw const AiException(AiProblem.busy);
    } on SocketException {
      throw const AiException(AiProblem.offline);
    } on HandshakeException {
      throw const AiException(AiProblem.notAnAi);
    } on http.ClientException {
      throw const AiException(AiProblem.offline);
    } on FormatException {
      throw const AiException(AiProblem.notAnAi);
    } on TypeError {
      throw const AiException(AiProblem.notAnAi);
    } on ArgumentError {
      throw const AiException(AiProblem.badKey); // a key with characters that can't be in a header
    } finally {
      client.close();
    }
  }
}
