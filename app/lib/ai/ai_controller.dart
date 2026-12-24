// The one place the rest of the app talks to about AIs: which are added, what they may read, and their keys.
// Opened the first time it is needed, like the capture module, so it can never stop the app from starting.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'ai_tester.dart';
import 'catalog/ai_catalog.dart';
import 'catalog/ai_directory.dart';
import 'catalog/model_choice.dart';
import 'model/ai_model.dart';
import 'model/ai_provider.dart';
import 'model/saved_ai.dart';
import 'net/ai_client.dart';
import 'net/ai_problem.dart';
import 'sample_page.dart';
import 'store/ai_store.dart';

/// What a refresh found, for one line on the screen.
class RefreshResult {
  const RefreshResult({this.problem, this.added = const [], this.nowUsed});
  final AiProblem? problem;
  final List<String> added;

  /// A new model that Automatic uses from now on.
  final String? nowUsed;
}

class AiController extends ChangeNotifier {
  AiController(this.catalog, this._store, this._client,
      {Future<Uint8List> Function() sample = SamplePage.load, Future<AiDirectory?> Function()? downloadDirectory, DateTime Function()? clock})
      : _download = downloadDirectory,
        _now = clock ?? DateTime.now {
    _tester = AiTester(_client, catalog, sample, improveDirectory: updateDirectory);
  }

  static Future<AiController>? _opening;

  /// The app's own controller. Throws if it can't be opened; the next call tries again.
  static Future<AiController> open() => _opening ??= _open().onError((Object e, StackTrace st) {
        _opening = null;
        Error.throwWithStackTrace(e, st);
      });

  static Future<AiController> _open() async {
    final folder = Directory(p.join((await getApplicationSupportDirectory()).path, 'ai'));
    final store = AiStore(const DeviceSecretStore(), folder);
    final shipped = await compute(_parseDirectory, await rootBundle.loadString(AiCatalog.directoryAsset));
    final catalog = AiCatalog.parse(await rootBundle.loadString(AiCatalog.providersAsset), shipped);
    try {
      final saved = await store.directory();
      final newer = saved == null ? null : await compute(_parseDirectory, saved);
      if (newer != null && (newer.generated?.isAfter(shipped.generated ?? DateTime(2000)) ?? false)) catalog.directory = newer;
    } catch (e) {
      debugPrint('Saved AI directory ignored: ${e.runtimeType}');
    }
    final c = AiController(catalog, store, AiClient(), downloadDirectory: () => _downloadDirectory(catalog.knownDirectoryIds));
    await c.load();
    return c;
  }

  final AiCatalog catalog;
  final AiStore _store;
  final AiClient _client;
  final Future<AiDirectory?> Function()? _download;
  final DateTime Function() _now;
  late final AiTester _tester;

  List<SavedAi> _ais = const [];
  Map<PageKind, String> _readers = const {};
  List<SavedAi> get ais => _ais;
  Map<PageKind, String> get readers => _readers;
  ReadingPlan get plan => ReadingPlan.of(_ais, _readers);
  SavedAi? byId(String id) => _ais.where((a) => a.id == id).firstOrNull;

  Future<void> load() async {
    final s = await _store.load(catalog.builtInById);
    _ais = s.ais;
    _readers = s.readers;
    notifyListeners();
  }

  Future<void> _save(List<SavedAi> ais, [Map<PageKind, String>? readers]) async {
    final r = readers ?? _readers;
    await _store.save(AiSettings(ais: ais, readers: r));
    _ais = List.unmodifiable(ais);
    _readers = Map.unmodifiable(r);
    notifyListeners();
  }

  // ------------------------------------------------------------------ adding and testing

  /// Pasted keys often bring spaces or a line break along.
  static String tidyKey(String typed) => typed.replaceAll(RegExp(r'\s'), '');

  SavedAi draft(AiProvider p) =>
      byId(p.id) ??
      SavedAi(provider: p, keyEnd: '', addedAt: _now(), plan: p.freeRule == FreeRule.none ? ModelPlan.both : ModelPlan.free);

  /// Nothing is saved by a test.
  Future<TestResult> test(SavedAi ai, String key, {void Function(TestStep)? onStep}) => _tester.test(ai, key, onStep: onStep);

  /// Tests an AI that is already added, with the key it has. Null when its key is gone.
  Future<TestResult?> testSaved(SavedAi ai, {void Function(TestStep)? onStep}) async {
    final key = await _store.key(ai.id);
    return key == null ? null : test(ai, key, onStep: onStep);
  }

  /// Adds the AI, or replaces it when it is there already. The key is stored first: an AI is never listed without one.
  Future<void> add(SavedAi ai, String key, AiStatus status) async {
    await _store.saveKey(ai.id, key);
    await update(ai.copyWith(status: status, keyEnd: key.length > 8 ? key.substring(key.length - 4) : '••••'));
  }

  Future<void> update(SavedAi ai) {
    final known = byId(ai.id) != null;
    return _save([for (final a in _ais) a.id == ai.id ? ai : a, if (!known) ai]);
  }

  /// Erases the key first, so it is gone even if something fails after that.
  Future<void> remove(SavedAi ai) async {
    await _store.eraseKey(ai.id);
    await _save([for (final a in _ais) if (a.id != ai.id) a], {..._readers}..removeWhere((_, id) => id == ai.id));
  }

  /// [aiId] null: automatic.
  Future<void> setReader(PageKind kind, String? aiId) =>
      _save(_ais, {..._readers}..update(kind, (_) => aiId ?? '', ifAbsent: () => aiId ?? '')..removeWhere((_, id) => id.isEmpty));

  // ------------------------------------------------------------------ reading a page

  /// Who reads a page of this kind, best first. Empty: no AI is added that can.
  List<ReaderChoice> order(PageKind kind) => ReadingPlan.order(_ais, _readers, kind);

  /// Sends one page to one model and returns its answer. Only the page reader calls this, with covered pages only.
  /// What went wrong is remembered on the AI, so Settings shows it. Throws [AiException].
  Future<String> askPage(ReaderChoice by, Uint8List coveredJpeg, String question, Map<String, Object?> schema) async {
    final key = await _store.key(by.ai.id);
    if (key == null) throw const AiException(AiProblem.badKey);
    try {
      final answer = await _client.ask(by.ai.provider, key, by.model.id, coveredJpeg, question, schema: schema);
      await _setStatus(by.ai.id, AiStatus.working);
      return answer;
    } on AiException catch (e) {
      final status = switch (e.problem) {
        AiProblem.badKey => AiStatus.badKey,
        AiProblem.noCredit => AiStatus.noCredit,
        AiProblem.limit => AiStatus.limit,
        _ => null,
      };
      if (status != null) await _setStatus(by.ai.id, status);
      rethrow;
    }
  }

  Future<void> _setStatus(String aiId, AiStatus status) async {
    final ai = byId(aiId);
    if (ai == null || ai.status == status) return;
    try {
      await update(ai.copyWith(status: status));
    } catch (e) {
      debugPrint('The state of an AI could not be saved: ${e.runtimeType}'); // the page was read all the same
    }
  }

  // ------------------------------------------------------------------ keeping model lists new

  static const _daily = Duration(hours: 24);

  /// Refreshes the lists that are more than a day old. Quiet: a problem is left for the next time.
  Future<void> refreshOld() async {
    for (final a in [..._ais]) {
      final at = a.modelsAt;
      if (a.status != AiStatus.badKey && (at == null || _now().difference(at) > _daily)) await refresh(a.id);
    }
  }

  /// Gets the AI's newest list. A new model that Automatic would prefer has to read the sample page first.
  Future<RefreshResult> refresh(String aiId) async {
    final before = byId(aiId);
    final key = before == null ? null : await _store.key(aiId);
    if (before == null || key == null) return const RefreshResult(problem: AiProblem.badKey);
    try {
      final listed = await _client.listModels(before.provider, key);
      if (catalog.isMissing(before.provider, listed)) await updateDirectory();
      final old = {for (final m in before.models) m.id};
      var ai = _tester.withModels(before, listed);
      final added = old.isEmpty ? const <AiModel>[] : [for (final m in ai.models) if (!old.contains(m.id)) m];
      final now = _now();
      ai = ai.copyWith(
        newSince: {
          for (final e in before.newSince.entries) if (now.difference(e.value).inDays < 14) e.key: e.value,
          for (final m in added) m.id: now,
        },
        untried: {...before.untried.where((id) => ai.models.any((m) => m.id == id)), for (final m in added) m.id},
        status: switch (before.status) {
          AiStatus.badKey => AiStatus.untested, // it was just accepted
          AiStatus.limit when now.difference(before.modelsAt ?? now) > _daily => AiStatus.working,
          final s => s,
        },
      );
      final was = ModelChoice.automatic(ai, PageKind.handwritten)?.id;
      ai = await _tryNew(ai, key);
      final latest = byId(aiId);
      if (latest == null) return const RefreshResult(); // removed meanwhile
      // Choices made on the screen while this was running win.
      await update(ai.copyWith(plan: latest.plan, picks: latest.picks));
      final use = ModelChoice.automatic(ai, PageKind.handwritten);
      return RefreshResult(added: [for (final m in added) m.name], nowUsed: use != null && use.id != was && added.any((m) => m.id == use.id) ? use.name : null);
    } on AiException catch (e) {
      final now = byId(aiId);
      if (e.problem == AiProblem.badKey && now != null) await update(now.copyWith(status: AiStatus.badKey));
      return RefreshResult(problem: e.problem);
    }
  }

  /// Tries the new models Automatic would take, at most two at a time to spare the free limit.
  Future<SavedAi> _tryNew(SavedAi ai, String key) async {
    var a = ai;
    for (var i = 0; i < 2; i++) {
      final wanted = ModelChoice.preferredUntried(a);
      if (wanted == null) break;
      final r = await _tester.tryModel(a, key, wanted);
      a = r.ai;
      if (r.problem != null && a.untried.contains(wanted.id)) break; // limit, busy or offline: next time
    }
    return a;
  }

  /// Downloads the public directory if it can. Never throws; the one already here keeps working.
  Future<void> updateDirectory() async {
    try {
      final d = await _download?.call();
      if (d == null || d.entries.length < 20) return; // not a real copy
      catalog.directory = d;
      notifyListeners();
      await _store.saveDirectory(d);
    } catch (e) {
      debugPrint('AI directory not updated: ${e.runtimeType}');
    }
  }

  /// For the search screen: a directory more than a week old is replaced in the background.
  Future<void> updateOldDirectory() async {
    final at = catalog.directory.generated;
    if (at == null || _now().difference(at).inDays >= 7) await updateDirectory();
  }

  static Future<AiDirectory?> _downloadDirectory(Set<String> known) async {
    final client = http.Client();
    try {
      final r = await client.get(Uri.parse(AiDirectory.url)).timeout(const Duration(seconds: 60));
      if (r.statusCode != 200 || r.bodyBytes.length > 40 * 1024 * 1024) return null;
      return await compute(_parseApi, (r.bodyBytes, known, DateTime.now().toUtc()));
    } finally {
      client.close();
    }
  }
}

AiDirectory _parseDirectory(String text) => AiDirectory.fromJson(jsonDecode(text) as Map<String, Object?>);

AiDirectory _parseApi((Uint8List, Set<String>, DateTime) a) =>
    AiDirectory.fromApi(jsonDecode(utf8.decode(a.$1)) as Map<String, Object?>, a.$3, known: a.$2);
