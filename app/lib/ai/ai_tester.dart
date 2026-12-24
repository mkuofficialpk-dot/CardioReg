// The test an AI has to pass before it is used: connect, check the key, read the sample page.

import 'dart:typed_data';

import 'catalog/ai_catalog.dart';
import 'catalog/model_choice.dart';
import 'model/ai_model.dart';
import 'model/ai_provider.dart';
import 'model/saved_ai.dart';
import 'net/ai_client.dart';
import 'net/ai_problem.dart';
import 'sample_page.dart';

enum TestStep { connect, key, page }

class TestResult {
  const TestResult(this.ai, {this.problem, this.failedAt, this.score = 0, this.modelName = ''});

  /// The AI with its model list and what was learned about its models.
  final SavedAi ai;
  final AiProblem? problem;
  final TestStep? failedAt;

  /// Values read right on the sample page.
  final int score;

  /// The model that was tried last.
  final String modelName;
  bool get passed => problem == null;
}

class AiTester {
  AiTester(this._client, this._catalog, this._sample, {required this.improveDirectory});
  final AiClient _client;
  final AiCatalog _catalog;
  final Future<Uint8List> Function() _sample;

  /// Gets a newer directory when the AI lists models this one has never heard of.
  final Future<void> Function() improveDirectory;

  /// More models are tried only when one turns out not to be usable with this key.
  static const _tries = 3;

  Future<TestResult> test(SavedAi ai, String key, {void Function(TestStep)? onStep}) async {
    onStep?.call(TestStep.connect);
    final List<AiModel> listed;
    try {
      listed = await _client.listModels(ai.provider, key);
    } on AiException catch (e) {
      final reached = e.problem == AiProblem.badKey || e.problem == AiProblem.noCredit || e.problem == AiProblem.limit;
      return TestResult(ai, problem: e.problem, failedAt: reached ? TestStep.key : TestStep.connect);
    }
    onStep?.call(TestStep.page);
    if (_catalog.isMissing(ai.provider, listed)) await improveDirectory();
    final fresh = withModels(ai.copyWith(unusable: {}, untried: {}), listed);
    return _readSample(fresh, key);
  }

  SavedAi withModels(SavedAi ai, List<AiModel> listed) {
    var out = ai.copyWith(models: _catalog.describe(ai.provider, listed, provenFree: ai.provenFree), modelsAt: DateTime.now());
    // Nothing free on the list: the choice between free and paid has no meaning, so it must not hide everything.
    if (out.models.isNotEmpty && !out.models.any(out.plan.allows)) out = out.copyWith(plan: ModelPlan.both);
    return out;
  }

  Future<TestResult> _readSample(SavedAi ai, String key) async {
    var a = ai;
    TestResult? last;
    for (var i = 0; i < _tries; i++) {
      final model = ModelChoice.inUse(a, PageKind.handwritten);
      if (model == null) break;
      final r = await tryModel(a, key, model);
      if (r.passed) return r;
      last = r;
      final another = r.problem == AiProblem.modelUnavailable || (r.problem == AiProblem.cannotRead && model.photos != true);
      if (!another || a.picks[PageKind.handwritten] == model.id) return r;
      a = r.ai;
    }
    return last ?? TestResult(a, problem: AiProblem.cannotRead, failedAt: TestStep.page);
  }

  /// Lets one model read the sample page and remembers what that showed.
  Future<TestResult> tryModel(SavedAi ai, String key, AiModel model) async {
    try {
      final score = SamplePage.score(await _client.ask(ai.provider, key, model.id, await _sample(), SamplePage.question));
      if (score < SamplePage.enough) {
        return TestResult(_unusable(ai, model), problem: AiProblem.cannotRead, failedAt: TestStep.page, score: score, modelName: model.name);
      }
      final free = model.free == null && ai.plan == ModelPlan.free && ai.provider.freeRule == FreeRule.listed;
      return TestResult(
        ai.copyWith(
          status: AiStatus.working,
          untried: {...ai.untried}..remove(model.id),
          unusable: {...ai.unusable}..remove(model.id),
          provenFree: free ? {...ai.provenFree, model.id} : null,
          models: free ? [for (final m in ai.models) m.id == model.id ? m.withFree(true) : m] : null,
        ),
        score: score,
        modelName: model.name,
      );
    } on AiException catch (e) {
      final itself = e.problem == AiProblem.modelUnavailable || e.problem == AiProblem.cannotRead;
      return TestResult(itself ? _unusable(ai, model) : ai, problem: e.problem, failedAt: e.problem == AiProblem.badKey ? TestStep.key : TestStep.page, modelName: model.name);
    }
  }

  SavedAi _unusable(SavedAi ai, AiModel m) => ai.copyWith(unusable: {...ai.unusable, m.id}, untried: {...ai.untried}..remove(m.id));
}
