// Reads pages with the AIs the user added in Settings. The bridge between the capture module, which has pages but
// knows no AI, and the AI module, which has AIs but knows no pages.
//
// One page: ask the best AI for its kind; when that one is busy, used up or fails, the next one; check the answer in code;
// for an ICU sheet let another AI read the numbers again. Only covered pages come in here ([CoveredPage]).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../ai/ai_controller.dart';
import '../ai/catalog/model_choice.dart';
import '../ai/model/ai_model.dart';
import '../ai/net/ai_problem.dart';
import '../capture/model/read_job.dart';
import '../capture/model/section_read.dart';
import '../capture/reading/page_reader.dart';
import 'icu_packager.dart';
import 'page_packager.dart';
import 'reading_rules.dart';
import 'reply.dart';

class AiPageReader implements PageReader {
  AiPageReader({Future<AiController> Function() open = AiController.open, Future<String> Function(String path)? loadAsset, DateTime Function()? clock})
      : _open = open,
        _loadAsset = loadAsset ?? rootBundle.loadString,
        _now = clock ?? DateTime.now;

  final Future<AiController> Function() _open;
  final Future<String> Function(String path) _loadAsset;
  final DateTime Function() _now;

  Future<ReadingRules>? _rules;
  Future<ReadingRules> _loadRules() => _rules ??= ReadingRules.load(_loadAsset).onError((Object e, StackTrace st) {
        _rules = null; // the next page tries again
        Error.throwWithStackTrace(e, st);
      });

  /// Models asked for one page before it is given back to the queue.
  static const _tries = 3;

  @override
  Future<bool> get isSetUp async {
    try {
      final ai = await _open();
      return PageKind.values.any((k) => ai.order(k).isNotEmpty);
    } catch (e) {
      debugPrint('Reader: the AI settings could not be opened: ${e.runtimeType}');
      return false;
    }
  }

  @override
  Future<PageOutcome> read(PageRequest request, {bool Function()? cancelled}) async {
    bool stopped() => cancelled?.call() ?? false;
    try {
      final ai = await _open(), rules = await _loadRules();
      final readers = _readersFor(ai, request.tier);
      if (readers.isEmpty) {
        return request.tier == ReadTier.strongOther
            ? const PageFailed(ReadFailure.other, 'there is no other AI to read it again')
            : PageFailed.notSetUp;
      }
      final question = rules.question(request.section);
      final asked = await _ask(ai, readers, request, question, stopped, (reply, by) {
        final answer = PagePackager(rules).pack(request.section, reply, by: by.name, dates: request.dates);
        return (reply, by, answer);
      });
      if (asked case _Asked(failed: final failed?)) return failed;
      final (reply, by, answer) = asked.value!;

      // An answer that is about to be read again is not worth a second reader yet.
      final toVerify = request.route.verify != 'none' && _hasHours(answer) && (answer.doubts.isEmpty || request.tier == ReadTier.strongOther);
      if (!toVerify || stopped()) return PageRead(answer);
      return PageRead(await _verified(ai, rules, request, reply, by, answer, stopped));
    } catch (e, st) {
      debugPrint('Reader: a page could not be read: ${e.runtimeType}\n$st'); // never the error's text: it can hold values
      return const PageFailed(ReadFailure.other, 'reading stopped');
    }
  }

  static bool _hasHours(PageAnswer a) => mapsIn(mapOrEmpty(a.result['evidence'])['icu_rows']).any((r) => r['list'] == 'readings');

  static List<ReaderChoice> _readersFor(AiController ai, ReadTier tier) {
    final order = ai.order(tier == ReadTier.fast ? PageKind.printed : PageKind.handwritten);
    if (tier != ReadTier.strongOther || order.isEmpty) return order;
    return _othersThan(order.first, order);
  }

  /// Another company's AI first: two models of one company make the same mistakes.
  static List<ReaderChoice> _othersThan(ReaderChoice first, List<ReaderChoice> order) => [
        for (final r in order) if (r.ai.id != first.ai.id) r,
        for (final r in order) if (r.ai.id == first.ai.id && r.model.id != first.model.id) r,
      ];

  // ------------------------------------------------------------------ the second reader

  /// The same answer with every cell marked where another AI read something else. If none can check it, it says so.
  Future<PageAnswer> _verified(AiController ai, ReadingRules rules, PageRequest request, Map<String, Object?> reply, ReaderChoice by,
      PageAnswer answer, bool Function() stopped) async {
    final others = _othersThan(by, ai.order(PageKind.handwritten));
    if (others.isNotEmpty) {
      final asked = await _ask(ai, others, request, rules.icuCheck, stopped, (short, second) {
        final sheet = IcuPackager(rules).packCheck(short, dates: request.dates);
        // Only empty cells is not a check.
        if (sheet == null || !sheet.hasHours) throw const ReplyException();
        return PagePackager(rules).pack(request.section, reply, by: by.name, dates: request.dates, second: sheet, secondBy: second.ai.name);
      }, tries: 2);
      if (asked.value case final checked?) return checked;
    }
    final evidence = {
      ...mapOrEmpty(answer.result['evidence']),
      'warnings': [others.isEmpty ? 'Only one AI is added, so no second AI checked this ICU sheet.' : 'The second AI could not check this ICU sheet now.'],
    };
    return PageAnswer({...answer.result, 'evidence': evidence}, doubts: answer.doubts);
  }

  // ------------------------------------------------------------------ asking, one model after the other

  Future<_Asked<T>> _ask<T>(AiController ai, List<ReaderChoice> readers, PageRequest request, PageQuestion question,
      bool Function() stopped, T Function(Map<String, Object?> reply, ReaderChoice by) use, {int tries = _tries}) async {
    PageFailed? waiting, broken;
    final now = _now();
    final rested = [for (final r in readers) if (!_isResting(r, now)) r];
    if (rested.isEmpty) return _Asked.failed(_allBusy(readers, now));
    for (final by in rested.take(tries)) {
      for (var attempt = 0; attempt < 2; attempt++) {
        if (stopped()) return const _Asked.failed(PageFailed(ReadFailure.other, 'reading was stopped'));
        try {
          final words = attempt == 0 ? question.words : '${question.words}\n\nYour last reply could not be used. Reply again with the complete JSON object only.';
          final value = use(readReply(await ai.askPage(by, request.page.jpeg, words, question.schema)), by);
          _rests.remove(by.id);
          return _Asked.of(value);
        } on ReplyException {
          broken = PageFailed(ReadFailure.other, '${by.ai.name} gave an answer that could not be used');
        } on AiException catch (e) {
          if (e.problem == AiProblem.offline) return const _Asked.failed(PageFailed(ReadFailure.offline, 'no internet'));
          final rest = _rest(by, e);
          if (e.problem == AiProblem.limit || e.problem == AiProblem.busy) {
            waiting = PageFailed(ReadFailure.busy, _why(by, e.problem), retryAfter: rest);
          } else {
            broken = PageFailed(ReadFailure.other, _why(by, e.problem));
          }
          break; // the next model
        }
      }
    }
    // A model that is only busy is worth waiting for.
    return _Asked.failed(waiting ?? broken!);
  }

  static String _why(ReaderChoice by, AiProblem problem) => switch (problem) {
        AiProblem.limit => '${by.ai.name} has reached its limit for now',
        AiProblem.busy => '${by.ai.name} is busy',
        AiProblem.badKey => '${by.ai.name} no longer accepts its key',
        AiProblem.noCredit => '${by.ai.name} has no credit left',
        AiProblem.modelUnavailable => '${by.model.name} can\'t be used with this key',
        AiProblem.cannotRead => '${by.model.name} could not read the page',
        _ => '${by.ai.name} did not take the page',
      };

  // ------------------------------------------------------------------ rests

  /// Models that said "not now", and until when they are left alone. Both lanes share this.
  final _rests = <String, ({DateTime until, int inARow})>{};

  bool _isResting(ReaderChoice r, DateTime now) => _rests[r.id]?.until.isAfter(now) ?? false;

  /// As long as the AI asked for, else longer each time.
  Duration _rest(ReaderChoice by, AiException e) {
    final inARow = _rests[by.id]?.inARow ?? 0;
    final first = switch (e.problem) {
      AiProblem.busy => const Duration(seconds: 30),
      AiProblem.limit => const Duration(minutes: 1),
      _ => const Duration(minutes: 10),
    };
    final wait = e.retryAfter ?? first * (1 << inARow.clamp(0, 5));
    _rests[by.id] = (until: _now().add(wait), inARow: inARow + 1);
    return wait;
  }

  PageFailed _allBusy(List<ReaderChoice> readers, DateTime now) {
    final soonest = readers.map((r) => _rests[r.id]!.until).reduce((a, b) => a.isBefore(b) ? a : b);
    return PageFailed(ReadFailure.busy, readers.length == 1 ? '${readers.first.ai.name} is busy' : 'every AI is busy',
        retryAfter: soonest.difference(now));
  }
}

class _Asked<T> {
  const _Asked.of(T this.value) : failed = null;
  const _Asked.failed(PageFailed this.failed) : value = null;
  final T? value;
  final PageFailed? failed;
}
